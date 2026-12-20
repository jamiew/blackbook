class Tag < ApplicationRecord
  # Attributes the API publishes, in schema order so the XML element order does
  # not move. An allowlist, so adding a column never publishes it by accident.
  PUBLIC_ATTRIBUTES = %w[
    id application author comment_count created_at description
    gml_application gml_keywords gml_username gml_version
    image_content_type image_file_name image_file_size image_updated_at
    likes_count location remote_image slug title updated_at uuid
    views_count
  ].freeze

  # Everything else, so a new column that is in neither list fails a spec
  # (spec/models/tag_spec.rb) instead of appearing in the API.
  #
  # ip is the uploader's address. user_id and cached_tag_list are internal.
  # remote_secret is accepted from ?secret= and never read back. The
  # gml_uniquekey pair identifies a device; see UNIQUEKEY_ELEMENT.
  PRIVATE_ATTRIBUTES = %w[
    ip user_id cached_tag_list remote_secret gml_uniquekey gml_uniquekey_hash
  ].freeze

  belongs_to :user, optional: true
  has_many :favorites, as: :object

  validates_associated :user, on: :create

  before_save   :copy_gml_temp_to_gml_object
  before_create :build_gml_object
  after_create  :save_gml_object
  after_create  :create_notification
  after_save    :index_keywords, if: :saved_change_to_gml_keywords?

  scope :from_device, -> { where.not(gml_uniquekey: nil) }

  # Fixed picks across original captures, EyeWriter and DustTag.
  FEATURED = [161, 158, 1399, 60, 155, 1336, 818, 147, 842].freeze

  # Explicit selections stay independent of inconsistent upload metadata.
  NYC = [161, 158, 1399].freeze # KATSU, Jesus Saves, SEEN.
  GRAFFITI_ANALYSIS_MARKER = "Source: Evan Roth's official Graffiti Analysis 2.0 tag archive".freeze
  GRAFFITI_ANALYSIS_HIGHLIGHTS = [
    'SEEN', 'TWIST', 'AMAZE', 'KET ONE', 'JONONE', 'KATSU', 'COCO 144', 'PART1', "L'ATLAS", 'NUG',
    'SYAN', 'SUN7', 'SWOON', 'David Choe', 'Chris Stain'
  ].freeze
  GRAFFITI_ANALYSIS_SERIES = %w[SYAN VERBS MASK OAKLY TEAM].freeze
  GRAFFITI_ANALYSIS_ORIGINS = ['HELL', 'AVONE', 'JESUS SAVES', 'KATSU'].freeze
  SETS = {
    'featured' => 'Featured',
    'graffiti-analysis' => 'Graffiti Analysis',
    'more-than-ink' => 'More Than Ink',
    'tag-series' => 'Tag Series',
    'origins' => 'Origins',
    'tempt1' => 'Tempt1',
    'nyc' => 'NYC',
    'latest' => 'Latest'
  }.freeze
  SET_DESCRIPTIONS = {
    'featured' => 'Hand-picked graffiti tags. Replay each drawing or download its original motion data.',
    'graffiti-analysis' => 'The official Graffiti Analysis 2.0 tag gallery: 103 motion captures by 36 writers and artists.',
    'more-than-ink' => "A 000000book selection from Evan Roth's official gallery, named after the project's “more than just ink” tagline.",
    'tag-series' => 'Repeated captures by the same writers reveal rhythm, variation and movement across a series.',
    'origins' => 'A 000000book selection of captures by HELL, AVONE, JESUS SAVES and KATSU from the official project gallery.',
    'tempt1' => 'Drawings TEMPT1 made with the EyeWriter. Replay the tags and download their original GML files.',
    'nyc' => 'A 000000book selection of captures by KATSU, JESUS SAVES and SEEN from the official project gallery.',
    'latest' => 'The latest GML uploads, newest first. Replay and download their motion data.'
  }.freeze

  def self.curated(name)
    case name
    when 'featured'
      in_order_of(:id, FEATURED)
    when 'nyc'
      in_order_of(:id, NYC)
    when 'graffiti-analysis'
      graffiti_analysis.order(:author, :title, :id)
    when 'more-than-ink'
      graffiti_analysis.where(author: GRAFFITI_ANALYSIS_HIGHLIGHTS).order(:author, :title, :id)
    when 'tag-series'
      graffiti_analysis.where(author: GRAFFITI_ANALYSIS_SERIES).order(:author, :title, :id)
    when 'origins'
      graffiti_analysis.where(author: GRAFFITI_ANALYSIS_ORIGINS).order(:author, :title, :id)
    when 'tempt1'
      # The original EyeWriter archive predates account ownership.
      where(user_id: User.where(login: 'tempt1').select(:id))
        .or(where.not(remote_image: [nil, ''])).order(created_at: :desc, id: :desc)
    else
      order(created_at: :desc, id: :desc)
    end
  end

  def self.graffiti_analysis
    where('description LIKE ?', "%#{sanitize_sql_like(GRAFFITI_ANALYSIS_MARKER)}%")
  end

  # Counted when the page, the file or the player payload is loaded, never per
  # loop or per thumbnail. One UPDATE, no callbacks, and updated_at stays put
  # so the ETag does not change.
  def count_view!
    self.class.increment_counter(:views_count, id, touch: false) # rubocop:disable Rails/SkipsModelValidations
  end

  # gml_keywords is a comma-separated list.
  def keyword_list
    gml_keywords.to_s.split(',').map(&:strip).compact_blank
  end

  # The rows keyword search reads. Duplicates within a tag ("NYC,nyc")
  # collapse under the table's case-insensitive key.
  def index_keywords
    TagKeyword.where(tag_id: id).delete_all
    return if keyword_list.empty?

    TagKeyword.insert_all(keyword_list.map { |keyword| { keyword:, tag_id: id } }) # rubocop:disable Rails/SkipsModelValidations
  end

  # Seek to a random primary key rather than ORDER BY RAND(), which sorted all
  # 76,000 rows on every hit and made the cheapest-looking public endpoint the
  # most expensive one we serve. This is two index lookups and a PK seek.
  #
  # Deleted ids leave gaps, so a row just after a gap comes up slightly more
  # often. That does not matter for "show me something".
  def self.random
    lowest = minimum(:id)
    highest = maximum(:id)
    return nil if lowest.nil?

    where(id: rand(lowest..highest)..).order(:id).first || order(:id).first
  end

  def self.hash_uniquekey(string)
    Digest::SHA1.hexdigest(string)
  end

  # Tag images come from apps and GMLImageRenderer, not user uploads, so they
  # skip filetype validation. Variants keep the Paperclip-era geometry so
  # backfilled images render the same.
  has_one_attached :image do |attachable|
    attachable.variant :large,  resize_to_limit: [600, 600]
    attachable.variant :medium, resize_to_limit: [300, 300]
    attachable.variant :small,  resize_to_fill:  [100, 100]
    attachable.variant :tiny,   resize_to_fill:  [32, 32]
  end

  def default_image_url(style) = "/images/defaults/tag_#{style}.jpg"

  # True when the image was drawn from the GML rather than captured alongside
  # it. Two of Tempt's drawings survive only as GML, and thousands of other
  # tags never had a thumbnail, so a render is often the only picture there is.
  def image_generated?
    image.attached? && image.blob.metadata['generated'].present?
  end

  # Form fields that are not columns.
  attr_accessor :gml_file, :existing_application_id
  attr_accessor :validation_results
  attr_writer :gml_object

  def gml_object
    @gml_object ||= GmlObject.new(tag: self)
  end

  # TEMPT1's EyeWriter photos were hosted on fffff.at, named after the GML file.
  # That host no longer serves them, so the site never links there; the API
  # still reports the URL as provenance.
  def self.remote_image_prefix
    "http://fffff.at/tempt1/photos/data/eyetags"
  end

  def remote_image
    return nil if attributes['remote_image'].blank?

    "#{self.class.remote_image_prefix}/#{attributes['remote_image'].gsub('gml', 'png')}"
  end

  # The device uniqueKey stays private: it identifies one person's phone, so it
  # never leaves the server in any format. Its hash groups anonymous uploads
  # (anon-xxxxx); it no longer pairs uploads with accounts.
  #
  # Stripped from the served string rather than from the parsed document,
  # because a Nokogiri round-trip would reformat every .gml download.
  UNIQUEKEY_ELEMENT = %r{<uniqueKey>.*?</uniqueKey>}m

  # What #gml is allowed to become once it leaves the building. Everything that
  # serves GML goes through here; #gml itself stays raw because the upload path
  # reads the uniqueKey out of it.
  def public_gml(opts = {})
    gml(opts)&.gsub(UNIQUEKEY_ELEMENT, '')
  end

  # The raw GML, stored on disk by GmlObject. iphone_rotate=1 is for old
  # clients that cannot turn a sideways capture themselves.
  def gml(opts = {})
    return nil if gml_object.data.blank?
    return rotated_gml if opts[:iphone_rotate].to_s == '1'

    @memoized_gml ||= gml_object.data
  end

  def data = gml

  def data=(arg)
    @gml_temp = arg
    gml_object.data = arg
  end

  def rotated_gml
    Rails.cache.fetch(rotated_gml_cache_key) { rotate_gml.to_s }
  end

  # Written to disk on save. Takes an uploaded file as well as a string.
  def gml=(fresh)
    fresh = fresh.read if fresh.is_a?(ActionDispatch::Http::UploadedFile)
    @gml_temp = fresh
  end

  # The GML as a Hash. Parsing is expensive, so the result is cached.
  def gml_hash
    @gml_hash ||= Rails.cache.read(gml_hash_cache_key)
    if @gml_hash.blank?
      @gml_hash = convert_gml_to_hash
      Rails.cache.write(gml_hash_cache_key, @gml_hash)
    end
    @gml_hash
  end

  # Compact payload for the canvas player: just the strokes, as flat
  # [x, y, time] triples. The full #as_json ships the whole XML-as-JSON tree,
  # which is several times larger and makes the player dig through a shape that
  # changes depending on how many strokes and points a tag happens to have.
  #
  # Timing is passed through untouched, including gaps and out-of-order stamps.
  # The player repairs it and reports what it had to do, so bad captures stay
  # visible instead of being silently smoothed over here.
  def player_data
    @player_data ||= build_player_data
  end

  def build_player_data
    drawing, header, env = player_gml_parts
    up = env['up']
    screen = hash_node(env['screenBounds'])
    client = hash_node(header['client'])
    strokes = player_strokes(drawing)

    { id: id,
      app: sexy_app_name.presence,
      screen: { x: Float(screen['x'], exception: false),
                y: Float(screen['y'], exception: false) },
      # Which way was up, so the client can settle rotation with the same
      # function the reference player uses. `rotate` stays for older clients.
      up: up.is_a?(Hash) ? { x: Float(up['x'], exception: false), y: Float(up['y'], exception: false) } : nil,
      rotate: landscape_capture?(env),
      client: client['name'],
      strokes: strokes }
  end

  # Strokes, points and the last timestamp in seconds, before the player has
  # repaired the timeline. Parses the GML, so it is for one tag's page, never a list.
  def stats
    @stats ||= begin
      strokes = player_data[:strokes]
      { strokes: strokes.size, points: strokes.sum { |stroke| stroke[:points].size },
        seconds: strokes.flat_map { |stroke| stroke[:points] }.map(&:last).max || 0 }
    end
  end

  # What the player's head shows before JS has repaired the timeline: strokes,
  # points, seconds, and whether the capture was sideways. player.js replaces
  # it with the repaired numbers, in the same shape, so nothing moves.
  def readout
    strokes, points, seconds = stats.values_at(:strokes, :points, :seconds)
    ["#{strokes} #{strokes == 1 ? 'stroke' : 'strokes'}", "#{points} pts", format('%05.2fs', seconds),
     (landscape_capture? ? 'rot 90°' : nil)].compact.join('  //  ')
  end

  # player_data cut down for a grid of thumbnails: every Nth point, three
  # decimal places, no per-stroke styling. Thirty of these on a page come to
  # around 150KB, where thirty player_datas would be megabytes.
  PREVIEW_POINTS = 300

  def preview_data
    full = player_data
    total = full[:strokes].sum { |stroke| stroke[:points].size }
    step = [(total.to_f / PREVIEW_POINTS).ceil, 1].max

    strokes = full[:strokes].map do |stroke|
      points = stroke[:points]
      # The first point of every slice, and always the last, so each stroke
      # still ends where the hand did.
      kept = points.each_slice(step).map(&:first)
      kept << points.last unless kept.last.equal?(points.last)
      { points: kept.map { |x, y, t| [x.round(3), y.round(3), t.round(2)] } }
    end

    full.slice(:id, :app, :up, :rotate).merge(strokes: strokes)
  end

  # GML records which way was up at capture. An up vector along +x means the
  # device was held sideways and the points need a quarter turn. This is per
  # capture, not per app: one phone app wrote both orientations over the years.
  def landscape_capture?(env = nil)
    env = player_gml_parts.last if env.nil?
    up = hash_node(hash_node(env)['up'])
    x = Float(up['x'], exception: false) || 0.0
    y = Float(up['y'], exception: false) || 0.0
    x.abs > y.abs
  end

  # The public columns plus the parsed GML. `only:` is forced so a caller
  # cannot publish anything else; in ActiveRecord it beats any `except`.
  def as_json(opts = {})
    hash = super(opts.merge(only: PUBLIC_ATTRIBUTES))
    hash.reject! { |_k, v| v.blank? }
    hash[:gml] = gml_hash['gml'] || gml_hash['GML'] || {}
    hash
  end

  # The public columns, without empty values.
  #
  # Options pass through to Hash#to_xml because Array#to_xml calls this for
  # each element with :builder, :root and :skip_instruct set.
  def to_xml(options = {})
    attributes.slice(*PUBLIC_ATTRIBUTES).compact_blank.to_xml(options)
  end

  def gml_document
    return nil if gml.blank?

    @document ||= Nokogiri::XML(gml)
  rescue ArgumentError
    Rails.logger.error "Error parsing GML document for id=#{id}"
    nil
  end

  # Metadata from the GML <header>, copied to columns on create.
  def gml_header
    doc = gml_document
    return {} if doc.nil?

    client = (doc / 'header' / 'client').first
    attrs = {
      gml_application: client && (client / 'name').text,
      gml_username: client && (client / 'username').text,
      gml_keywords: client && (client / 'keywords').text,
      gml_uniquekey: client && (client / 'uniqueKey').text,
      location: client && (client / 'location').text
    }
    attrs[:gml_uniquekey_hash] = self.class.hash_uniquekey(attrs[:gml_uniquekey]) if attrs[:gml_uniquekey].present?
    attrs
  end

  # A stable codename for anonymous uploads from one device.
  def secret_username
    return nil if gml_uniquekey_hash.blank?

    "anon-#{gml_uniquekey_hash[-5..]}"
  end

  # The app the uploader named, else the one in the GML header.
  def sexy_app_name
    application.presence || gml_application.presence || ''
  end

  def favorited_by?(user)
    favorites.exists?(user_id: user.id)
  end

  # v2: v1 entries were built before uniqueKey was stripped, so serving one
  # would leak the key the rest of this class works to hide.
  def gml_hash_cache_key
    "tag/#{id}/gml_hash/v2"
  end

  def convert_gml_to_hash
    return {} if public_gml.blank?

    # Built from public_gml, not gml_document, so the nested `gml` in a .json
    # response cannot carry the uniqueKey either.
    Hash.from_xml(Nokogiri::XML(public_gml).to_xml)
  rescue StandardError => e
    Rails.logger.error "ERROR: could not parse GML for Tag #{id} into a hash: #{e}"
    {}
  end

  def rotated_gml_cache_key
    "tag/#{id}/rotated_gml"
  end

  # Swaps x and y, a quarter turn.
  def rotate_gml
    doc = gml_document
    (doc / 'drawing' / 'stroke' / 'pt').each do |pt|
      x = (pt / 'x')[0].content
      (pt / 'x')[0].content = (pt / 'y')[0].content
      (pt / 'y')[0].content = (1.0 - x.to_f).to_s
    end
    doc
  rescue StandardError => e
    Rails.logger.error "ERROR: could not rotate GML for #{id}: #{e}"
    nil
  end

  # Errors, warnings and recommendations for the validator. A key appears only
  # when its checks ran, so a document that fails to parse has errors alone.
  def validate_gml
    errors = []
    warnings = []
    recommendations = []
    begin
      errors << check_for_tag('stroke', "No <stroke> tags - at least 1 stroke required")
      errors << check_for_tag('pt', "No <pt> tags - GML requires at least 1 point. This isn't 'EmptyML'")
      errors << check_for_tag('x', "Missing <x> tags inside your <pt>'s")
      errors << check_for_tag('y', "Missing <y> tags inside your <pt>'s")

      warnings << check_for_tag('time',
                                "No <time> tags in your <pt> tags! Capturing time data makes things much more interesting.")
      warnings << check_for_tag('client', "No <client> tag - provide some info about your app!")
      warnings << check_for_tag('environment', "No <environment> tag")
      warnings << check_for_tag('up', "No <up> tag in your <environment> - is this horizontal or landscape?!")
      warnings << check_for_tag('screenBounds',
                                "No <screenBounds> tag in your <environment> - otherwise apps might draw it in the wrong aspect ratio")

      recommendations << check_for_tag('uniqueKey',
                                       "No <uniqueKey> tag - a random ID per device groups that device's uploads on 000000book")
      source = gml_document.to_s
      unless source.include?("\n")
        recommendations << "You don't have any newlines. Proper formatting makes your GML nice & human-readable"
      end
      # Two spaces count as a tab.
      unless source.include?("\t") || source.include?('  ')
        recommendations << "You don't have any tabs. Indenting is the bomb yo"
      end
    rescue StandardError => e
      errors << "Error parsing GML (malformed XML?)#{": #{e.class} - #{e}" if Rails.env.development?}"
    end

    results = { errors:, warnings:, recommendations: }.reject { |_, list| list.empty? }
    self.validation_results = results.transform_values(&:compact)
  end

  private

  def player_gml_parts
    source = hash_node(gml_hash)
    root = hash_node(source['gml'] || source['GML'])
    tag = hash_node(root['tag'])
    [tag['drawing'], hash_node(tag['header']), hash_node(tag['environment'])]
  end

  # EyeWriter stores several drawing sections in one capture.
  def player_strokes(drawing)
    strokes = Array.wrap(drawing).compact.flat_map do |layer|
      layer.is_a?(Hash) ? Array.wrap(layer['stroke']) : []
    end
    strokes.filter_map do |stroke|
      next unless stroke.is_a?(Hash)

      points = Array.wrap(stroke['pt']).filter_map do |pt|
        next unless pt.is_a?(Hash)

        x = Float(pt['x'], exception: false)
        y = Float(pt['y'], exception: false)
        next if x.nil? || y.nil?

        [x.round(5), y.round(5), (Float(pt['time'], exception: false) || 0.0).round(4)]
      end
      next if points.empty?

      { color: stroke['color'], brush: Float(stroke['brush'] || stroke['stroke_size'], exception: false),
        drips: ActiveModel::Type::Boolean.new.cast(stroke['dripping']) || false, points: points }
    end
  end

  def hash_node(value)
    value.is_a?(Hash) ? value : {}
  end

  def create_notification
    Notification.create(subject: self, verb: 'created', user: user)
  end

  # Replaces the placeholder GmlObject with one holding the upload, then reads
  # the header into columns.
  def build_gml_object
    self.gml_object = GmlObject.new(tag_id: id).tap { |obj| obj.data = @gml_temp }
    assign_remote_image
    gml_header.each { |key, value| public_send("#{key}=", value) if value.present? }
  end

  def save_gml_object
    gml_object.tag_id ||= id
    gml_object.save!
  end

  def copy_gml_temp_to_gml_object
    gml_object.data = @gml_temp if @gml_temp.present?
  end

  # EyeWriter tags name their photo in the header's <filename>. See #remote_image.
  def assign_remote_image
    filename = (gml_document / 'header' / 'filename').first&.inner_html if gml_document
    self.remote_image = filename if filename.present?
  end

  def check_for_tag(tag, message)
    message if (gml_document / tag).blank?
  end
end
