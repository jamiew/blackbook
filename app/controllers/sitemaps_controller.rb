# The sitemap index and the files it lists: the site's pages, then every tag in
# files of TAGS_PER_FILE consecutive ids, so the whole database is reachable
# without walking /data. A tag file is a primary-key range scan plus the image
# attachments in that range; nothing here reads GML.
class SitemapsController < ApplicationController
  TAGS_PER_FILE = 10_000

  before_action { expires_in 1.day, public: true }

  def index
    # The newest change in each file, by file number. Cached because it groups
    # every row in the table.
    @tag_files = Rails.cache.fetch('sitemaps/tag-files', expires_in: 1.hour) do
      Tag.group(Arel.sql("(id - 1) DIV #{TAGS_PER_FILE} + 1")).maximum(:updated_at).sort.to_h
    end
  end

  def pages
    @docs = DocsPage.all
    @apps = Visualization.approved.select(:id, :name, :updated_at)
    @users = User.where(id: Tag.where.not(user_id: nil).select(:user_id)).select(:id, :login, :updated_at).order(:id)
  end

  def tags
    first = ((params[:file].to_i - 1) * TAGS_PER_FILE) + 1
    ids = first...(first + TAGS_PER_FILE)
    scope = Tag.where(id: ids)
    return head(:not_found) if first < 1 || !scope.exists?

    # A still attached after the fact does not touch its tag, so the images
    # are part of the validator too.
    images = ActiveStorage::Attachment.where(record_type: 'Tag', name: 'image', record_id: ids)
    return unless stale?(etag: [scope.maximum(:updated_at), images.pick(Arel.sql('COUNT(*), MAX(id)'))], public: true)

    @tags = scope.select(:id, :updated_at).order(:id).with_attached_image
  end
end
