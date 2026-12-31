# Profiles and applications as JSON-LD.
module PageSeoHelper
  def profile_structured_data(user, total)
    url = user_url(user)
    {
      '@context' => 'https://schema.org', '@type' => 'ProfilePage', 'url' => url,
      'dateCreated' => user.created_at&.iso8601,
      'mainEntity' => {
        '@type' => 'Person', '@id' => "#{url}#person", 'name' => user.name.presence || user.login,
        'alternateName' => (user.login if user.name.present? && user.name != user.login),
        'url' => url, 'description' => user.tagline.presence, 'sameAs' => website_href(user.website),
        'image' => (absolute_url(attachment_url(user, :photo, :medium)) if user.photo.attached?),
        'agentInteractionStatistic' => { '@type' => 'InteractionCounter', 'userInteractionCount' => total,
                                         'interactionType' => 'https://schema.org/WriteAction' }
      }.compact
    }.compact
  end

  def app_structured_data(app)
    image = app.cover_path || (attachment_url(app, :image, :large) if app.image.attached?)
    {
      '@context' => 'https://schema.org', '@type' => 'SoftwareApplication',
      'name' => app.name, 'url' => visualization_url(app), 'applicationCategory' => 'DesignApplication',
      'description' => app.description.presence, 'softwareVersion' => app.version.presence,
      'author' => app.authors.presence && { '@type' => 'Person', 'name' => app.authors },
      'sameAs' => website_href(app.website), 'downloadUrl' => website_href(app.download),
      'codeRepository' => website_href(app.source_url),
      'datePublished' => app.approved_at&.to_date&.iso8601,
      'image' => (absolute_url(image) if image)
    }.compact
  end

  def apps_structured_data(apps, description, canonical_url)
    offset = (apps.current_page - 1) * apps.per_page
    {
      '@context' => 'https://schema.org', '@type' => 'CollectionPage', 'name' => 'GML applications',
      'description' => description, 'url' => canonical_url,
      'mainEntity' => {
        '@type' => 'ItemList', 'numberOfItems' => apps.total_entries,
        'itemListElement' => apps.each_with_index.map do |app, index|
          { '@type' => 'ListItem', 'position' => offset + index + 1,
            'item' => { '@type' => 'SoftwareApplication', 'name' => app.name, 'url' => visualization_url(app),
                        'applicationCategory' => 'DesignApplication' } }
        end
      }
    }
  end
end
