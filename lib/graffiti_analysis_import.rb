require Rails.root.join('lib/gml_fingerprint')
require Rails.root.join('lib/graf_to_gml')
require Rails.root.join('lib/graffiti_analysis_source')

# Imports the official Graffiti Analysis 2.0 tag gallery without replacing user data.
class GraffitiAnalysisImport
  MANIFEST = Rails.root.join('db/graffiti_analysis/manifest.tsv')
  APPLICATION = 'Graffiti Analysis'.freeze
  SOURCE_MARKER = Tag::GRAFFITI_ANALYSIS_MARKER
  LICENSE = 'Project media: CC BY-NC-SA 3.0 US.'.freeze

  COLUMNS = %i[
    source_path kind source_sha256 image_path image_sha256 artist title source_date preferred_id candidate_ids
  ].freeze
  Entry = Struct.new(*COLUMNS, keyword_init: true) do
    def source_key = File.basename(source_path, File.extname(source_path))
    def known_ids = candidate_ids.to_s.split(',').filter_map { |id| Integer(id, exception: false) }
  end

  Report = Struct.new(:verified, :reused, :created, :updated, :images_attached, :images_kept, :duplicates, :failed,
                      keyword_init: true) do
    def print
      # This is a command-line report from a Rake task, not application logging.
      # rubocop:disable-next Rails/Output
      puts "\n  sources verified:   #{verified}",
           "  existing tags:      #{reused}",
           "  tags created:       #{created}",
           "  metadata repaired:  #{updated}",
           "  images attached:    #{images_attached}",
           "  existing images:    #{images_kept}",
           "  duplicate matches:  #{duplicates.size}",
           "  errors:             #{failed.size}"
      # rubocop:disable-next Rails/Output
      duplicates.first(20).each { |message| puts "    duplicate #{message}" }
      # rubocop:disable-next Rails/Output
      failed.first(20).each { |message| puts "    error     #{message}" }
    end
  end

  def initialize(dry_run: false, manifest: MANIFEST, source_dir: ENV.fetch('GRAFFITI_ANALYSIS_SOURCE_DIR', nil))
    @dry_run = dry_run
    @manifest_path = Pathname.new(manifest)
    @source = GraffitiAnalysisSource.new(source_dir:)
    @report = Report.new(verified: 0, reused: 0, created: 0, updated: 0, images_attached: 0, images_kept: 0,
                         duplicates: [], failed: [])
    @source_fingerprints = {}
  end

  def run
    entries.each { |entry| import(entry) }
    @report
  rescue StandardError => e
    @report.failed << "import stopped: #{e.message}"
    @report
  end

  private

  def entries
    return @entries if defined?(@entries)

    @entries = @manifest_path.readlines.filter_map { |line| parse_entry(line) }
    duplicates = @entries.group_by(&:source_path).select { |_path, rows| rows.many? }.keys
    raise "duplicate manifest paths: #{duplicates.join(', ')}" if duplicates.any?

    @entries
  end

  def parse_entry(line)
    return if line.start_with?('#') || line.strip.empty?

    values = line.chomp.split("\t", -1)
    raise "bad manifest row: #{line.inspect}" unless values.size == COLUMNS.size

    Entry.new(**COLUMNS.zip(values).to_h)
  end

  def import(entry)
    gml, image = source_files(entry)
    fingerprint = source_fingerprint(entry, gml)
    return if fingerprint.nil?

    matches, strict_conflicts = matching_tags(entry, gml, fingerprint)
    return fail_entry(entry, conflict_message(strict_conflicts)) if matches.empty? && strict_conflicts.any?

    if matches.any?
      reuse(entry, image, matches)
    else
      create(entry, gml, image)
    end
  rescue StandardError => e
    fail_entry(entry, e.message)
  end

  def source_files(entry)
    source = @source.fetch(entry.source_path, entry.source_sha256)
    image = @source.fetch(entry.image_path, entry.image_sha256)
    gml = entry.kind == 'graf' ? GrafToGml.call(source.read, artist: entry.artist, title: entry.title) : source.read
    [gml, image]
  end

  def source_fingerprint(entry, gml)
    fingerprint = GmlFingerprint.call(gml)
    return fail_entry(entry, 'source is not valid GML') if fingerprint.nil?

    duplicate = @source_fingerprints[fingerprint]
    return fail_entry(entry, "duplicates #{duplicate} inside the source archive") if duplicate

    @source_fingerprints[fingerprint] = entry.source_path
    @report.verified += 1
    fingerprint
  end

  def matching_tags(entry, gml, fingerprint)
    candidates, strict_ids = candidates_for(entry, gml)
    matches = candidates.select { |tag| GmlFingerprint.call(tag.gml.to_s) == fingerprint }
    conflicts = candidates.select { |tag| strict_ids.include?(tag.id) && matches.exclude?(tag) }
    [matches, conflicts]
  end

  def candidates_for(entry, gml)
    strict_ids = entry.known_ids
    marker_ids = Tag.where('description LIKE ?', "%#{Tag.sanitize_sql_like(source_token(entry))}%").pluck(:id)
    strict_ids |= marker_ids
    client = Nokogiri::XML(gml).at_xpath('//header/client/name')&.text.presence
    discovered_ids = Tag.where(gml_application: [entry.source_key, client].compact.uniq).pluck(:id)
    [Tag.where(id: strict_ids | discovered_ids).to_a, strict_ids]
  end

  def reuse(entry, image, matches)
    canonical = choose_canonical(entry, matches)
    extras = matches.reject { |tag| tag.id == canonical.id }
    if extras.any?
      @report.duplicates << "#{entry.source_path}: canonical #{canonical.id}; also #{extras.map(&:id).join(', ')}"
    end
    repair(canonical, entry, image)
  end

  def choose_canonical(entry, matches)
    preferred = Integer(entry.preferred_id, exception: false)
    matches.find { |tag| tag.id == preferred } || matches.min_by(&:id)
  end

  def repair(tag, entry, image)
    return unless attribution_valid?(tag, entry)

    attributes = metadata_for(tag, entry)
    changed = attributes.any? { |key, value| tag.public_send(key) != value }
    had_image = tag.image.attached?
    persist_metadata(tag, attributes) if changed
    persist_image(tag, image, entry.image_path) unless had_image
    count_repair(changed, had_image)
  end

  def attribution_valid?(tag, entry)
    return true if tag.author.blank? || tag.author.casecmp?(entry.artist)

    fail_entry(entry, "tag #{tag.id} credits #{tag.author.inspect}, expected #{entry.artist.inspect}")
    false
  end

  def persist_metadata(tag, attributes)
    tag.update!(attributes) unless @dry_run
  end

  def persist_image(tag, image, name)
    attach_image(tag, image, name) unless @dry_run
  end

  def count_repair(changed, had_image)
    @report.reused += 1
    @report.updated += 1 if changed
    had_image ? @report.images_kept += 1 : @report.images_attached += 1
  end

  def metadata_for(tag, entry)
    {
      author: entry.artist,
      title: tag.title.presence || entry.title,
      application: tag.application.presence || APPLICATION,
      description: merged_description(tag.description, entry)
    }
  end

  def create(entry, gml, image)
    @report.created += 1
    @report.images_attached += 1
    return if @dry_run

    tag = Tag.create!(data: gml, application: APPLICATION, author: entry.artist, title: entry.title,
                      description: provenance(entry), created_at: Time.zone.parse("#{entry.source_date} 12:00 UTC"))
    Notification.where(subject: tag, verb: 'created').delete_all
    attach_image(tag, image, entry.image_path)
  end

  def attach_image(tag, path, name)
    tag.image.attach(io: path.open('rb'), filename: File.basename(name), content_type: 'image/jpeg')
    tag.image.blob.update!(metadata: tag.image.blob.metadata.merge(generated: false))
  end

  def merged_description(current, entry)
    return current if current.to_s.include?(source_token(entry))

    [current.presence, provenance(entry)].compact.join("\n\n")
  end

  def provenance(entry)
    conversion = entry.kind == 'graf' ? ' Converted from the original .graf recording.' : nil
    "#{source_token(entry)}. Archive file date: #{entry.source_date}; exact capture time unrecorded. " \
      "#{LICENSE}#{conversion}"
  end

  def source_token(entry)
    "#{SOURCE_MARKER} [#{entry.source_path}]"
  end

  def conflict_message(conflicts)
    "candidate tag data differs: #{conflicts.map(&:id).join(', ')}"
  end

  def fail_entry(entry, reason)
    @report.failed << "#{entry.source_path}: #{reason}"
    nil
  end
end
