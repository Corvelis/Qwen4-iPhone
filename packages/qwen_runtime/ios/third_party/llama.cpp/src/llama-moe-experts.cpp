#include "llama-moe-experts.h"

#include "llama-impl.h"
#include "llama-model-loader.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <limits>
#include <stdexcept>
#include <unordered_set>

namespace {

ggml_type parse_type(std::string name) {
    std::transform(name.begin(), name.end(), name.begin(), [](unsigned char value) {
        return (char) std::tolower(value);
    });

    for (int value = 0; value < GGML_TYPE_COUNT; ++value) {
        const auto type = (ggml_type) value;
        const char * type_name = ggml_type_name(type);
        if (!type_name) {
            continue;
        }
        std::string candidate(type_name);
        std::transform(candidate.begin(), candidate.end(), candidate.begin(), [](unsigned char item) {
            return (char) std::tolower(item);
        });
        if (candidate == name) {
            return type;
        }
    }

    throw std::runtime_error(format("unknown MoE experts quant type '%s'", name.c_str()));
}

bool routed_family(const std::string & family) {
    return family == "ffn_gate_exps" ||
           family == "ffn_up_exps" ||
           family == "ffn_down_exps" ||
           family == "ffn_gate_up_exps";
}

}

llama_moe_experts::llama_moe_experts(const char * input_path) {
    namespace fs = std::filesystem;

    if (!input_path || input_path[0] == '\0') {
        throw std::invalid_argument("MoE experts path is empty");
    }

    const fs::path input(input_path);
    const fs::path manifest_path = fs::is_directory(input) ? input / "manifest.json" : input;
    const fs::path manifest_dir = manifest_path.parent_path();

    std::ifstream stream(manifest_path);
    if (!stream.is_open()) {
        throw std::runtime_error(format("failed to open MoE experts manifest '%s'", manifest_path.string().c_str()));
    }

    nlohmann::json manifest;
    stream >> manifest;

    if (manifest.value("schema_version", 0) != 1) {
        throw std::runtime_error("unsupported MoE experts schema version");
    }
    // 兼容旧 manifest：早期写的是 `sidecar_kind`。数据格式改名不该让已生成的
    // 13 GiB 产物作废，所以这里两个 key 都收。
    const std::string kind = manifest.contains("experts_kind")
        ? manifest.value("experts_kind", std::string())
        : manifest.value("sidecar_kind", std::string());
    if (kind != "omni_moe_gguf" && kind != "flashmoe_gguf") {
        throw std::runtime_error(format("unsupported MoE experts kind '%s'", kind.c_str()));
    }
    const std::string layout = manifest.value("layout", std::string());
    if (layout != "layer_major_expert" && layout != "expert_major") {
        throw std::runtime_error(format("MoE experts layout '%s' is not expert-major", layout.c_str()));
    }

    const auto & model = manifest.at("model");
    n_expert = model.at("expert_count").get<int32_t>();
    n_expert_used = model.at("expert_used_count").get<int32_t>();
    if (n_expert <= 0 || n_expert_used <= 0 || n_expert_used > n_expert) {
        throw std::runtime_error("invalid expert counts in MoE experts manifest");
    }

    std::unordered_set<int32_t> layers;
    for (const auto & item : manifest.at("entries")) {
        const std::string family = item.at("tensor_family").get<std::string>();
        if (!routed_family(family)) {
            continue;
        }

        llama_moe_experts_entry entry;
        entry.layer = item.at("layer").get<int32_t>();
        entry.tensor_name = item.at("tensor_name").get<std::string>();
        entry.tensor_family = family;
        entry.path = (manifest_dir / item.at("repacked_file").get<std::string>()).string();
        entry.type = parse_type(item.at("quant_type").get<std::string>());
        entry.offset = item.at("repacked_offset").get<size_t>();
        entry.tensor_bytes = item.at("exact_byte_length").get<size_t>();
        entry.bytes_per_expert = item.at("bytes_per_expert").get<size_t>();
        entry.expert_stride = item.at("expert_stride").get<size_t>();
        entry.expert_count = item.value(
            "expert_count",
            entry.bytes_per_expert == 0 ? 0 : (int32_t) (entry.tensor_bytes / entry.bytes_per_expert));

        if (entry.layer < 0 || entry.bytes_per_expert == 0 || entry.expert_count != n_expert) {
            throw std::runtime_error(format("invalid MoE experts entry '%s'", entry.tensor_name.c_str()));
        }
        if (entry.offset > std::numeric_limits<size_t>::max() - entry.bytes_per_expert) {
            throw std::runtime_error(format("MoE experts entry '%s' overflows family extent", entry.tensor_name.c_str()));
        }
        const size_t family_end = entry.offset + entry.bytes_per_expert;
        if (entry.expert_stride < family_end) {
            throw std::runtime_error(format("invalid expert stride for MoE experts entry '%s'", entry.tensor_name.c_str()));
        }
        if ((size_t) (entry.expert_count - 1) >
            (std::numeric_limits<size_t>::max() - family_end) / entry.expert_stride) {
            throw std::runtime_error(format("MoE experts entry '%s' overflows file extent", entry.tensor_name.c_str()));
        }

        const size_t required = (size_t) (entry.expert_count - 1) * entry.expert_stride +
                                family_end;
        std::error_code error;
        const size_t file_size = (size_t) fs::file_size(entry.path, error);
        if (error || file_size < required) {
            throw std::runtime_error(format(
                "MoE experts file '%s' is too small for tensor '%s'",
                entry.path.c_str(), entry.tensor_name.c_str()));
        }

        bytes_per_slot += entry.bytes_per_expert;
        layers.insert(entry.layer);
        if (!entries.emplace(entry.tensor_name, std::move(entry)).second) {
            throw std::runtime_error("duplicate tensor in MoE experts manifest");
        }
    }

    if (entries.empty()) {
        throw std::runtime_error("MoE experts manifest has no routed expert tensors");
    }
    n_layer = (int32_t) layers.size();
}

llama_moe_experts::llama_moe_experts(const llama_model_loader & loader, const llama_hparams & hparams) {
    const auto * metadata = loader.metadata;
    const auto version_key = gguf_find_key(metadata, "les.moe.version");
    const auto layout_key = gguf_find_key(metadata, "les.moe.layout");
    if (loader.file_name.empty() || loader.files.size() != 1 ||
        version_key < 0 || gguf_get_kv_type(metadata, version_key) != GGUF_TYPE_UINT32 ||
        gguf_get_val_u32(metadata, version_key) != 1 ||
        layout_key < 0 || gguf_get_kv_type(metadata, layout_key) != GGUF_TYPE_STRING) {
        throw std::runtime_error("MiniCPM5 LCO requires a single GGUF with LES layout version 1");
    }

    n_expert = hparams.n_expert;
    n_expert_used = hparams.n_expert_used;
    const int32_t first_layer = hparams.n_layer_dense_lead;
    n_layer = hparams.n_layer() - first_layer;
    const auto layout = nlohmann::json::parse(gguf_get_val_str(metadata, layout_key));
    const auto & layers = layout.at("layers");
    if (layout.value("layout", std::string()) != "expert_major_packed" ||
        !layers.is_array() || n_layer <= 0 || layers.size() != (size_t) n_layer ||
        n_expert_used <= 0 || n_expert_used > n_expert) {
        throw std::runtime_error("invalid MiniCPM5 LCO expert layout");
    }

    for (int32_t i = 0; i < n_layer; ++i) {
        const int32_t layer_id = first_layer + i;
        const auto & layer = layers.at(i);
        const auto & groups = layer.at("groups");
        if (layer.at("layer").get<int32_t>() != layer_id ||
            layer.at("n_expert").get<int32_t>() != n_expert ||
            layer.at("n_expert_used").get<int32_t>() != n_expert_used ||
            !groups.is_array() || groups.size() != 1) {
            throw std::runtime_error("invalid MiniCPM5 LCO layer");
        }

        const auto & group = groups.at(0);
        const std::string packed_name = format("blk.%d.moe_exps_packed.weight", layer_id);
        const auto * weight = loader.get_weight(packed_name.c_str());
        const auto stride = group.at("expert_stride").get<int64_t>();
        const auto & tensors = group.at("tensors");
        if (group.at("tensor_name").get<std::string>() != packed_name ||
            group.at("expert_begin").get<int64_t>() != 0 ||
            group.at("expert_count").get<int64_t>() != n_expert ||
            !weight || weight->tensor->type != GGML_TYPE_I8 || stride <= 0 ||
            weight->tensor->ne[0] != stride || weight->tensor->ne[1] != 1 ||
            weight->tensor->ne[2] != 1 || weight->tensor->ne[3] != n_expert ||
            !tensors.is_array() || tensors.size() != 3) {
            throw std::runtime_error("invalid MiniCPM5 LCO packed weight");
        }

        int64_t offset = 0;
        for (const auto & tensor : tensors) {
            const auto family = tensor.at("tensor_family").get<std::string>();
            const auto bytes = tensor.at("bytes_per_expert").get<int64_t>();
            if (family != "ffn_gate_exps" && family != "ffn_up_exps" && family != "ffn_down_exps") {
                throw std::runtime_error("invalid MiniCPM5 LCO expert tensor family");
            }
            if (tensor.at("offset_in_expert").get<int64_t>() != offset || bytes <= 0 || bytes > stride - offset) {
                throw std::runtime_error("invalid MiniCPM5 LCO expert tensor extent");
            }

            llama_moe_experts_entry entry;
            entry.layer = layer_id;
            entry.tensor_name = format("blk.%d.%s.weight", layer_id, family.c_str());
            entry.tensor_family = family;
            entry.path = loader.file_name;
            entry.type = parse_type(tensor.at("type").get<std::string>());
            entry.offset = weight->offs + (size_t) offset;
            entry.bytes_per_expert = bytes;
            entry.expert_stride = stride;
            entry.expert_count = n_expert;
            entry.tensor_bytes = (size_t) bytes * n_expert;
            if (!entries.emplace(entry.tensor_name, std::move(entry)).second) {
                throw std::runtime_error("duplicate MiniCPM5 LCO expert tensor");
            }
            offset += bytes;
        }
        if (offset != stride) {
            throw std::runtime_error("incomplete MiniCPM5 LCO expert tensor");
        }
        bytes_per_slot += (size_t) stride;
    }
}

const llama_moe_experts_entry * llama_moe_experts::find(const char * tensor_name) const {
    const auto found = entries.find(tensor_name);
    return found == entries.end() ? nullptr : &found->second;
}

int32_t llama_moe_experts::expert_count() const {
    return n_expert;
}

int32_t llama_moe_experts::expert_used_count() const {
    return n_expert_used;
}

int32_t llama_moe_experts::layer_count() const {
    return n_layer;
}

size_t llama_moe_experts::bytes_per_slot_all_layers() const {
    return bytes_per_slot;
}

std::unique_ptr<llama_moe_experts> llama_moe_experts::from_qwen4_gguf(
        llama_model_loader & loader, const llama_hparams & hparams) {
    if (loader.file_name.empty() || loader.file_paths.size() != loader.files.size()) {
        throw std::runtime_error("Qwen4 expert streaming requires a file-backed GGUF");
    }

    std::unique_ptr<llama_moe_experts> result(new llama_moe_experts());
    result->n_expert = hparams.n_expert;
    result->n_expert_used = hparams.n_expert_used;
    result->n_layer = hparams.n_layer();

    for (int il = 0; il < result->n_layer; ++il) {
        auto add = [&](const char * family, bool required) -> bool {
            std::string name = format("blk.%d.%s.weight", il, family);
            const auto * weight = loader.get_weight(name.c_str());
            if (!weight && !required) {
                return false;
            }
            if (!weight || weight->tensor->ne[2] != result->n_expert ||
                    weight->tensor->ne[3] != 1 || !ggml_is_contiguous(weight->tensor)) {
                throw std::runtime_error(format("invalid GGUF expert tensor '%s'", name.c_str()));
            }
            auto & entry = result->entries[name];
            entry.layer = il;
            entry.tensor_name = name;
            entry.tensor_family = family;
            entry.path = loader.file_paths.at(weight->idx);
            entry.type = weight->tensor->type;
            entry.offset = weight->offs;
            entry.expert_count = result->n_expert;
            entry.bytes_per_expert = weight->tensor->nb[2];
            entry.expert_stride = entry.bytes_per_expert;
            entry.tensor_bytes = ggml_nbytes(weight->tensor);
            result->bytes_per_slot += entry.bytes_per_expert;
            loader.lazy_tensor_ranges[weight->idx].emplace_back(entry.offset, entry.offset + entry.tensor_bytes);
            return true;
        };
        add("ffn_down_exps", true);
        if (!add("ffn_gate_up_exps", false)) {
            add("ffn_gate_exps", true);
            add("ffn_up_exps", true);
        }
    }
    return result;
}
