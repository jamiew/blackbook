# Serves the markdown in docs/ as pages under /docs, so the API and GML
# documentation lives on the site as well as in the repo.
class DocsController < ApplicationController
  def show
    @doc = DocsPage.find(params[:path])
    return render(template: "docs/missing", formats: [:html], status: :not_found) if @doc.nil?

    # Agents and editors want the markdown itself: append .md to any docs URL.
    if request.path.end_with?(".md") || params[:format] == "md"
      return render(plain: @doc.markdown, content_type: "text/markdown")
    end

    response.headers["Link"] = %(<#{request.base_url}#{@doc.url_path}.md>; rel="alternate"; type="text/markdown")
    set_page_title @doc.title
  end

  # A plain-text index for crawlers and language models, per the llms.txt
  # convention. Served from the same file list as /docs, so it cannot drift.
  def llms
    @docs = DocsPage.all
    expires_in 1.hour, public: true
    render plain: llms_index, content_type: "text/plain"
  end

  # llms.txt followed by every public docs page, for an agent that wants the
  # whole reference in one request.
  def llms_full
    @docs = DocsPage.all
    pages = @docs.map { |page| "---\nSource: #{request.base_url}#{page.url_path}.md\n\n#{page.markdown}" }
    expires_in 1.hour, public: true
    render plain: [llms_index, *pages].join("\n\n"), content_type: "text/plain"
  end

  private

  def llms_index
    render_to_string(template: "docs/llms", formats: [:text])
  end
end
