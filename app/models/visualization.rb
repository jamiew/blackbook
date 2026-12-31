class Visualization < ApplicationRecord
  to_param :name

  # Editorial dates only. Keep the original submission and approval dates intact.
  PINNED_AT = {
    'Tag ASCII' => '2026-12-31',
    'Fat Tag Deluxe - Katsu Edition' => '2026-12-30',
    'Graffiti Analysis 2.0: DustTag' => '2026-12-29',
    'Webmarker' => '2026-12-28',
    'Graffiti Analysis' => '2026-12-27',
    'EyeWriter' => '2026-12-26'
  }.freeze
  PINNED_NAMES = PINNED_AT.sort_by(&:last).reverse.map(&:first).freeze

  COVERS = {
    'Tag ASCII' => 'tag-ascii',
    'Fat Tag Deluxe - Katsu Edition' => 'fat-tag',
    'Graffiti Analysis 2.0: DustTag' => 'dusttag',
    'Webmarker' => 'webmarker',
    'Graffiti Analysis' => 'graffiti-analysis',
    'EyeWriter' => 'eyewriter',
    'GML4U' => 'gml4u',
    '000000bot' => '000000bot',
    'canvasplayer' => 'canvasplayer',
    'PlaceMarker' => 'placemarker',
    'Experimental 3D renderer' => 'experimental-3d',
    'GML->DXF Converter' => 'gml-dxf',
    'kml2gml' => 'kml2gml',
    'GMLImageRenderer' => 'gml-image-renderer',
    'LASER Tag' => 'laser-tag',
    'Vanderplayer' => 'vanderplayer',
    'WebGML player' => 'webgml',
    'bareb0nes' => 'bareb0nes',
    'GMLStenciler' => 'gml-stenciler',
    'ofxGmlUploader' => 'ofx-gml-uploader',
    'PrintBot' => 'printbot',
    'Random GML Theremin' => 'theremin'
  }.freeze

  # Attributes the API publishes, in schema order.
  #
  # /apps/:id.json and .xml were never deliberately written: they once fell
  # back to dumping the whole record. This pins the shape. Internal owner ids
  # stay out, matching Tag.
  PUBLIC_ATTRIBUTES = %w[
    id approved_at authors created_at description download
    embed_callback embed_code embed_params embed_url
    image_content_type image_file_name image_file_size
    is_embeddable kind name slug source_url updated_at version website
  ].freeze

  # Everything else, so that adding a column without deciding which list it
  # belongs in fails a spec. See spec/models/visualization_spec.rb.
  # Both are internal owner ids: who submitted it, and which admin approved it.
  PRIVATE_ATTRIBUTES = %w[user_id approved_by].freeze

  # [label, value] pairs, in the order the form lists them.
  KINDS = [
    ['', ''], # Other/misc
    ['Flash', 'flash'],
    ['Javascript', 'javascript'],
    ['C++', 'cpp'],
    ['openFrameworks (C++)', 'openframeworks'],
    ['Processing', 'processing'],
    ['Ruby', 'ruby'],
    ['Python', 'python'],
    ['Java', 'java'],
    ['Other', 'other']
  ].freeze

  belongs_to :user, optional: true
  belongs_to :approver, class_name: 'User', foreign_key: :approved_by, optional: true

  validates :user_id, presence: { message: "can't be blank" }, on: :create
  validates_associated :user, on: :create
  validates :name, presence: { message: "can't be blank (and should be cool)" },
                   uniqueness: { message: "must be unique & that name already exists" }, on: :create
  validates :description, presence: { message: "can't be blank, what is this supposed to do?" }, on: :create
  validates :authors, presence: { message: "can't be blank, put your username if nothing else" }, on: :create
  validates :embed_url, presence: { message: "can't be blank" }, on: :create, if: :is_embeddable
  validates :source_url, format: { with: %r{\Ahttps?://}, message: 'must start with http:// or https://' }, allow_blank: true
  validate :reject_if_any_html

  scope :approved, -> { where('approved_at < ?', Time.zone.now) }
  # Open source means the code is somewhere you can read it.
  scope :open_source, -> { where.not(source_url: [nil, '']) }

  # Names some apps write into their GML that differ from the name they were
  # registered under. Fat Tag has written "Fat Tag - Katsu Edition" since
  # 2010 and is most of the archive.
  GML_NAMES = {
    'Fat Tag - Katsu Edition' => 'Fat Tag Deluxe - Katsu Edition',
    'FAT TAG Katsu ed.' => 'Fat Tag Deluxe - Katsu Edition',
    'DustTag: Graffiti Analysis 2.0' => 'Graffiti Analysis 2.0: DustTag'
  }.freeze

  # Every name a tag made with this app may carry.
  def self.tag_app_names(name)
    [name, *GML_NAMES.filter_map { |gml_name, registered| gml_name if registered == name }]
  end

  # SQL turning a tag's app name into the registered one.
  def self.registered_name_sql(column)
    whens = GML_NAMES.map { |gml_name, registered| sanitize_sql_array(['WHEN ? THEN ?', gml_name, registered]) }
    "CASE #{column} #{whens.join(' ')} ELSE #{column} END"
  end

  # Scan the archive once per naming column, excluding the second occurrence
  # when a tag names the same app in both. The outer join retains unused apps.
  scope :with_archived_tag_counts, lambda {
    application = registered_name_sql('application')
    gml_application = registered_name_sql('gml_application')
    joins(<<~SQL.squish)
      LEFT JOIN (
        SELECT app_name, COUNT(*) AS archived_tag_count
        FROM (
          SELECT #{application} AS app_name FROM tags WHERE application IS NOT NULL
          UNION ALL
          SELECT #{gml_application} AS app_name FROM tags
          WHERE gml_application IS NOT NULL
            AND (application IS NULL OR #{gml_application} <> #{application})
        ) tag_applications
        GROUP BY app_name
      ) tag_counts ON tag_counts.app_name = visualizations.name
    SQL
      .select('visualizations.*, COALESCE(tag_counts.archived_tag_count, 0) AS archived_tag_count')
  }

  after_create :create_notification

  has_one_attached :image do |attachable|
    attachable.variant :large,  resize_to_limit: [600, 600]
    attachable.variant :medium, resize_to_limit: [300, 300]
    attachable.variant :small,  resize_to_fill:  [100, 100]
    attachable.variant :tiny,   resize_to_fill:  [32, 32]
  end

  def cover_path
    cover = COVERS[name]
    "/images/apps/#{cover}.webp" if cover
  end

  def default_image_url(_style) = "/images/defaults/app.svg"

  # Backfilled images are exempt: some predate these rules and would make
  # otherwise valid records unsaveable.
  validate :image_is_a_supported_size_and_type, if: -> { image.attached? && image.changed_for_autosave? }

  SUPPORTED_IMAGE_TYPES = %w[image/jpeg image/pjpeg image/jpg image/gif image/png image/x-png].freeze
  MAX_IMAGE_SIZE = 1.megabyte

  def image_is_a_supported_size_and_type
    unless SUPPORTED_IMAGE_TYPES.include?(image.content_type)
      errors.add(:image, "Your thumbnail is not a valid image filetype (we accept JPG, PNG & GIF)")
    end

    return unless image.byte_size > MAX_IMAGE_SIZE

    errors.add(:image, 'Your thumbnail must be less than 1 megabyte (MB).')
  end

  def approved?
    approved_at && approved_at < Time.zone.now
  end

  # The label for `kind` from KINDS, or the raw value for anything not listed.
  def kind_name
    KINDS.rassoc(kind)&.first || kind
  end

  # Forced rather than left to the caller, so /apps/:id.json cannot publish a
  # column nobody meant to publish.
  def as_json(opts = {}) = super(opts.merge(only: PUBLIC_ATTRIBUTES))

  # Built from attributes like Tag#to_xml: ActiveRecord has no to_xml in Rails 8.
  def to_xml(opts = {}) = attributes.slice(*PUBLIC_ATTRIBUTES).to_xml(opts)

  private

  def create_notification
    Notification.create(subject: self, verb: 'created', user: user)
  end

  def reject_if_any_html
    attributes.each do |key, value|
      errors.add(key, "is invalid") if value.present? && value.instance_of?(String) && value.match(/href=/)
    end
  end
end
