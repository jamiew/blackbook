# Tags, collections of them and the dataset as a whole, as JSON-LD and meta
# descriptions. Only #tag_description and #tag_structured_data read the GML.
module TagSeoHelper
  # Who, with what, when and how much, for a tag page's meta description.
  # Parses the GML (Tag#stats), so a single tag's page only.
  def tag_description(tag)
    stats = tag.stats
    app = tag.sexy_app_name.presence
    name = tag.title.present? ? "#{tag.title.truncate(30)}, graffiti tag ##{tag.id}" : "Graffiti tag ##{tag.id}"
    text = "#{name} by #{tag_author(tag).truncate(30)}#{", drawn with #{app.truncate(30)}" if app} " \
           "in #{tag.created_at.year}"
    if stats[:strokes].positive?
      facts = [pluralize(stats[:strokes], 'stroke'), pluralize(number_with_delimiter(stats[:points]), 'point')]
      facts << "#{stats[:seconds].round(1)} seconds" if stats[:seconds].positive?
      text += ": #{facts.to_sentence}"
    end
    "#{text}. Replay it or download the GML.".truncate(170, separator: ' ')
  end

  # A page of tags as list items. Reads only columns and the preloaded image,
  # never the GML, so it is safe on any grid.
  def tag_list_structured_data(tags, name: nil)
    offset = (tags.current_page - 1) * tags.per_page
    {
      '@type' => 'ItemList', 'name' => name, 'numberOfItems' => tags.total_entries,
      'itemListElement' => tags.each_with_index.map do |tag, index|
        item = { '@type' => 'VisualArtwork', 'name' => "#{tag_name(tag)} by #{tag_author(tag)}", 'url' => tag_url(tag),
                 'artform' => 'Graffiti tag', 'dateCreated' => tag.created_at.iso8601 }
        item['thumbnailUrl'] = absolute_url(tag_thumbnail_url(tag)) if tag.image.attached?
        { '@type' => 'ListItem', 'position' => offset + index + 1, 'item' => item }
      end
    }.compact
  end

  def collection_structured_data(title, description, canonical_url, tags)
    {
      '@context' => 'https://schema.org', '@type' => 'CollectionPage',
      'name' => title, 'description' => description, 'url' => canonical_url,
      'isPartOf' => { '@id' => "#{request.base_url}/#website" },
      'mainEntity' => tag_list_structured_data(tags)
    }
  end

  def tag_structured_data(tag, description, set: nil)
    still = content_for(:og_image).presence && absolute_url(content_for(:og_image))
    url = tag_url(tag)
    {
      '@context' => 'https://schema.org', '@type' => 'VisualArtwork', '@id' => "#{url}#tag",
      'name' => tag_name(tag), 'url' => url, 'description' => description,
      'artform' => 'Graffiti tag', 'artMedium' => 'Motion capture, Graffiti Markup Language (GML)',
      'creator' => tag_creator(tag), 'contributor' => tag_uploader(tag),
      'dateCreated' => tag.created_at.iso8601, 'dateModified' => tag.updated_at&.iso8601,
      'keywords' => tag.gml_keywords.to_s.split(',').map(&:strip).compact_blank.presence,
      'contentLocation' => tag.location.presence && { '@type' => 'Place', 'name' => tag.location },
      'image' => still, 'thumbnailUrl' => still,
      'encoding' => tag_downloads(tag),
      'interactionStatistic' => { '@type' => 'InteractionCounter', 'interactionType' => 'https://schema.org/ViewAction',
                                  'userInteractionCount' => tag.views_count },
      'isAccessibleForFree' => true, 'publisher' => SeoHelper::PUBLISHER, 'isPartOf' => tag_part_of(set)
    }.compact
  end

  # Home > the collection or Data > the tag.
  def tag_breadcrumb_structured_data(tag, set: nil)
    parent = set ? [Tag::SETS.fetch(set), collection_url(set)] : ['Data', tags_url]
    breadcrumb_structured_data(parent, [tag_name(tag), tag_url(tag)])
  end

  def dataset_structured_data(total)
    {
      '@context' => 'https://schema.org', '@type' => 'Dataset', '@id' => "#{tags_url}#dataset",
      'name' => SeoHelper::DATASET_NAME,
      'description' => "Motion-captured graffiti tags as GML files. Each is a writer's hand as timed x and y " \
                       'coordinates, uploaded by capture apps since 2009. Public, no key needed.',
      'url' => tags_url, 'isAccessibleForFree' => true, 'temporalCoverage' => "2009/#{Date.current.year}",
      'keywords' => ['graffiti', 'graffiti tags', 'Graffiti Markup Language', 'GML', 'motion capture', 'handwriting'],
      'license' => 'https://opensource.org/license/mit',
      'creator' => SeoHelper::PUBLISHER.merge('@type' => 'Organization', 'name' => 'Free Art and Technology Lab',
                                              'url' => 'https://fffff.at'),
      'size' => "#{total} tags",
      'distribution' => [
        { '@type' => 'DataDownload', 'encodingFormat' => 'application/json', 'contentUrl' => tags_url(format: :json) },
        { '@type' => 'DataDownload', 'encodingFormat' => 'application/rss+xml',
          'contentUrl' => tags_url(format: :rss) },
        { '@type' => 'DataDownload', 'encodingFormat' => 'application/yaml', 'name' => 'OpenAPI description',
          'contentUrl' => "#{request.base_url}/openapi.yaml" }
      ]
    }
  end

  private

  def tag_downloads(tag)
    [
      { '@type' => 'DataDownload', 'name' => 'Graffiti Markup Language file',
        'contentUrl' => tag_url(tag, format: :gml), 'encodingFormat' => 'application/xml' },
      { '@type' => 'DataDownload', 'name' => 'Tag metadata with the GML parsed to JSON',
        'contentUrl' => tag_url(tag, format: :json), 'encodingFormat' => 'application/json' }
    ]
  end

  # The whole dataset, and the collection the visitor came through.
  def tag_part_of(set)
    dataset = { '@id' => "#{tags_url}#dataset" }
    return dataset unless set

    [{ '@type' => 'CollectionPage', 'name' => Tag::SETS.fetch(set), 'url' => collection_url(set) }, dataset]
  end

  # The credited artist, or whoever uploaded it when nobody is credited.
  def tag_creator(tag)
    person = { '@type' => 'Person', 'name' => tag_author(tag) }
    person['url'] = user_url(tag.user) if tag.user && (tag.author.blank? || tag.author.casecmp?(tag.user.login))
    person
  end

  # The account that uploaded a tag credited to someone else.
  def tag_uploader(tag)
    return if tag.user.nil? || tag.author.blank? || tag.author.casecmp?(tag.user.login)

    { '@type' => 'Person', 'name' => tag.user.login, 'url' => user_url(tag.user) }
  end
end
