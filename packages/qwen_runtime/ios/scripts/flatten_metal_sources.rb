require 'fileutils'
require 'set'

metal_root, output = ARGV
abort 'usage: flatten_metal_sources.rb METAL_ROOT OUTPUT' unless output
roots = [File.join(metal_root, 'kernels'), metal_root, File.dirname(metal_root)]
flatten = lambda do |path, seen|
  path = File.expand_path(path)
  return '' unless seen.add?(path)
  File.readlines(path).map do |line|
    if line.strip == '#pragma once'
      ''
    elsif line.strip == '__embed_ggml-common.h__'
      flatten.call(File.join(File.dirname(metal_root), 'ggml-common.h'), seen)
    elsif (match = line.match(/^\s*#include\s+"([^"]+)"/))
      include_path = roots.map { |root| File.join(root, match[1]) }.find { |p| File.file?(p) }
      abort "missing Metal header: #{match[1]}" unless include_path
      flatten.call(include_path, seen)
    else
      line
    end
  end.join
end
FileUtils.mkdir_p(output)
Dir.glob(File.join(metal_root, 'kernels', '*.metal')).sort.each do |source|
  File.write(File.join(output, File.basename(source) + '.txt'),
             "#define GGML_METAL_EMBED_LIBRARY 1\n" + flatten.call(source, Set.new))
end
