module TagsHelper
  def tag_browse_path(tag, context)
    tag_path(tag, context || {})
  end

  def tag_browse_back_path(context)
    context ||= {}
    set = context[:set]
    return root_path if set == 'featured'
    return tag_set_path(set, context.except(:set)) if set

    tags_path(context)
  end

  def tag_browse_back_label(context)
    set = context && context[:set]
    set ? "← #{Tag::SETS.fetch(set)}" : '← All data'
  end

  # default a title for a piece of data...
  def tag_title(tag)
    tag.title.presence || "##{tag.id}"
  end

  # A tag in titles and structured data: its own title when it has one.
  def tag_name(tag)
    tag.title.present? ? "#{tag.title}, tag ##{tag.id}" : "Tag ##{tag.id}"
  end

  def tag_user_link(tag)
    if !tag.user.nil?
      link_to tag.user.login, user_path(tag.user), class: 'username_link'
    elsif tag.secret_username.present?
      secret_username_link(tag.secret_username)
    else
      'Anonymous'
    end
  end

  def secret_username_link(secret_username)
    link_to secret_username, tags_path(user: secret_username), class: 'username_link anon'
  end

  def author_link(author)
    link_to author, tags_path(author:), class: 'author_link'
  end

  def application_link(app_name, _opts = {})
    return "[upload]" if app_name.blank?

    # Strip out the long-ass GA name...
    # shortname = (opts[:short] == true ? app_name.gsub('Graffiti Analysis ','GrafAnalysis') : app_name)
    shortname = app_name
    link_to shortname, tags_path(app: app_name), class: 'application_link anon'
  end

  def location_link(location, _opts = {})
    return "NULL" if location.blank?

    link_to(location, tags_path(location: location), class: 'location_link')
  end

  # Playback now lives in tags/_player.html.haml and player.js. The Flash
  # embed that used to be here pointed at a .swf and stopped working when the
  # plugin was withdrawn in 2020.
end
