# A tag's raw GML, kept as a file named after the tag's id.
class GmlObject
  attr_accessor :tag_id, :data

  # Reads the file when there is one for this tag.
  def initialize(tag_id: nil, tag: nil)
    self.tag_id = tag_id || tag&.id
    self.data = read_from_disk
  end

  def self.file_dir
    Rails.configuration.x.gml_data_dir.to_s
  end

  def filename
    return nil if tag_id.blank?

    "#{self.class.file_dir}/#{tag_id}.gml"
  end

  def valid?
    data.present? && tag_id.present?
  end

  def save!
    raise "invalid GmlObject, not saving" unless valid?

    store_on_disk
  end

  def store_on_disk
    raise "Filename is blank, cannot store on disk" if filename.blank?

    FileUtils.mkdir_p(self.class.file_dir)
    File.write(filename, data)
    true
  end

  def read_from_disk
    File.read(filename) if filename && File.exist?(filename)
  end
end
