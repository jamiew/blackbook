require 'digest'
require 'net/http'

# Reads the donated archive locally or from Evan Roth's canonical public copy.
class GraffitiAnalysisSource
  class Error < StandardError; end

  BASE_URL = 'https://archive.evan-roth.com/www/sites/graffitianalysis.com/tags'.freeze
  CACHE = Rails.root.join('tmp/graffiti-analysis-source')

  def initialize(source_dir: ENV.fetch('GRAFFITI_ANALYSIS_SOURCE_DIR', nil))
    @source_dir = source_dir.present? && Pathname.new(source_dir)
  end

  def fetch(relative, digest)
    return fetch_local(relative, digest) if @source_dir

    cached = CACHE.join(relative)
    return cached if cached.exist? && verified?(cached, digest)

    cached.delete if cached.exist?
    body = get("#{BASE_URL}/#{relative}")
    raise Error, "#{relative}: download failed" if body.nil?

    cached.dirname.mkpath
    cached.binwrite(body)
    return cached if verified?(cached, digest)

    cached.delete
    raise Error, "#{relative}: download did not match the manifest"
  end

  private

  def fetch_local(relative, digest)
    path = @source_dir.join(relative)
    raise Error, "#{relative}: source file is missing" unless path.file?
    raise Error, "#{relative}: source file does not match the manifest" unless verified?(path, digest)

    path
  end

  def verified?(path, digest)
    Digest::SHA256.file(path).hexdigest == digest
  end

  def get(url, hops: 3)
    uri = URI(url)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                                                   open_timeout: 10, read_timeout: 30) do |http|
      http.get(uri.request_uri)
    end
    return response.body if response.is_a?(Net::HTTPSuccess)

    if response.is_a?(Net::HTTPRedirection) && hops.positive?
      get(URI.join(url, response['location']).to_s, hops: hops - 1)
    end
  rescue StandardError
    nil
  end
end
