module TagsHelper
  # Collections ride in the URL; archive filters ride in a cookie (see
  # TagsController::ARCHIVE_CONTEXT_PARAMS).
  def tag_browse_path(tag, context)
    context&.dig(:set) ? tag_path(tag, context) : tag_path(tag)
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

  def tag_title(tag)
    tag.title.presence || "##{tag.id}"
  end

  # A tag in titles and structured data: its own title when it has one.
  def tag_name(tag)
    tag.title.present? ? "#{tag.title}, tag ##{tag.id}" : "Tag ##{tag.id}"
  end

  def tag_user_link(tag)
    if tag.user
      link_to tag.user.login, user_path(tag.user), class: 'username_link'
    elsif tag.secret_username.present?
      link_to tag.secret_username, tags_path(user: tag.secret_username), class: 'username_link anon'
    else
      'Anonymous'
    end
  end

  def author_link(author)
    link_to author, tags_path(author:), class: 'author_link'
  end

  def application_link(app_name)
    return "[upload]" if app_name.blank?

    link_to app_name, tags_path(app: app_name), class: 'application_link anon'
  end

  def location_link(location)
    return "NULL" if location.blank?

    link_to(location, tags_path(location: location), class: 'location_link')
  end
end
