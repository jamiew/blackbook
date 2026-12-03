# What a page says about itself to search engines and agents: the site, its
# link-preview card and breadcrumbs. TagSeoHelper and PageSeoHelper describe
# the page types as JSON-LD.
module SeoHelper
  PUBLISHER = { '@id' => 'https://fffff.at/#org' }.freeze
  SITE_DESCRIPTION = "An open database of motion-captured graffiti. Every tag is a GML file: the writer's hand " \
                     'as coordinates and timestamps, replayable by anyone.'.freeze
  DATASET_NAME = '000000book: the Graffiti Markup Language database'.freeze

  # The team as /about credits them.
  TEAM = {
    'Jamie Wilkinson' => 'http://jamiedubs.com/', 'Evan Roth' => 'https://www.evan-roth.com/',
    'Theodore Watson' => 'http://www.theowatson.com/', 'Chris Sugrue' => 'http://csugrue.com/',
    'Todd Vanderlin' => 'http://toddvanderlin.com/'
  }.freeze
  CONTRIBUTORS = { 'Manolis Perrakis' => 'http://art.manorius.com/' }.freeze

  # The site and its publisher, on every page. The search box searches GML
  # keywords, which is the one free-text field /data matches by substring.
  def site_structured_data
    {
      '@context' => 'https://schema.org',
      '@graph' => [
        { '@type' => 'WebSite', '@id' => "#{request.base_url}/#website", 'name' => '000000book',
          'alternateName' => ['#000000book', 'Blackbook'], 'url' => root_url, 'description' => SITE_DESCRIPTION,
          'inLanguage' => 'en', 'publisher' => PUBLISHER,
          'potentialAction' => {
            '@type' => 'SearchAction', 'query-input' => 'required name=search_term_string',
            'target' => { '@type' => 'EntryPoint', 'urlTemplate' => "#{tags_url}?keywords={search_term_string}" }
          } },
        { '@type' => 'Organization', '@id' => PUBLISHER['@id'], 'name' => 'Free Art and Technology Lab',
          'alternateName' => 'F.A.T. Lab', 'url' => 'https://fffff.at' }
      ]
    }
  end

  # The link-preview picture for a page about a tag: its own final image when
  # it has one, otherwise its strokes drawn by TagCard. With nothing to draw,
  # the page keeps the site card.
  def og_tag_card(tag, alt)
    if tag.image.attached?
      content_for :og_image, tag_thumbnail_url(tag, :large)
    elsif TagCard.new(tag).drawable?
      content_for :og_image, tag_card_path(tag)
      content_for :og_image_size, "#{TagCard::WIDTH}x#{TagCard::HEIGHT}"
    else
      return
    end
    content_for :og_image_alt, alt
  end

  # The page's own card as an absolute URL, or nil. content_for stores
  # HTML-escaped text, so an apostrophe in an upload's filename reads back
  # as &#39;, which is not a URL.
  def og_image_url
    path = content_for(:og_image).presence
    path && absolute_url(CGI.unescapeHTML(path))
  end

  # [name, url] pairs from below the home page down to this one.
  def breadcrumb_structured_data(*crumbs)
    {
      '@context' => 'https://schema.org', '@type' => 'BreadcrumbList',
      'itemListElement' => [['000000book', root_url], *crumbs].each_with_index.map do |(name, url), index|
        { '@type' => 'ListItem', 'position' => index + 1, 'name' => name, 'item' => url }
      end
    }
  end

  def collection_url(set)
    set == 'featured' ? root_url : tag_set_url(set)
  end

  def doc_structured_data(doc, description)
    {
      '@context' => 'https://schema.org', '@type' => 'TechArticle', 'headline' => doc.title,
      'description' => description, 'url' => request.base_url + doc.url_path, 'inLanguage' => 'en',
      'isPartOf' => { '@id' => "#{request.base_url}/#website" }, 'publisher' => PUBLISHER,
      'encoding' => { '@type' => 'MediaObject', 'encodingFormat' => 'text/markdown',
                      'contentUrl' => "#{request.base_url}#{doc.url_path}.md" }
    }
  end

  def about_structured_data
    {
      '@context' => 'https://schema.org', '@type' => 'AboutPage', 'name' => 'About 000000book', 'url' => about_url,
      'mainEntity' => { '@id' => "#{request.base_url}/#website" },
      'about' => PUBLISHER.merge('@type' => 'Organization', 'name' => 'Free Art and Technology Lab',
                                 'member' => people_structured_data(TEAM)),
      'contributor' => people_structured_data(CONTRIBUTORS)
    }
  end

  private

  def absolute_url(path)
    URI.join(request.base_url, path).to_s
  end

  def people_structured_data(people)
    people.map { |name, url| { '@type' => 'Person', 'name' => name, 'url' => url } }
  end
end
