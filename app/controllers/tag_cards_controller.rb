# The link-preview image for a tag with no final image: its strokes, drawn on
# the server so crawlers that run no JavaScript still get a picture.
class TagCardsController < ApplicationController
  rate_limit to: 300, within: 1.minute, name: 'cards',
             store: RATE_LIMIT_STORE,
             with: -> { too_many_requests(retry_after: 1.minute) }

  def show
    tag = Tag.find(params[:id])
    card = TagCard.new(tag)
    return head(:not_found) unless card.drawable?

    expires_in 1.week, public: true
    return unless stale?(etag: card.cache_key, last_modified: tag.updated_at, public: true)

    send_data Rails.cache.fetch(card.cache_key) { card.png }, type: 'image/png', disposition: 'inline'
  end
end
