require 'rails_helper'

RSpec.describe 'archive views' do
  it 'uses /data/latest for the HTML collection and keeps the JSON latest endpoint' do
    FactoryBot.create(:tag, created_at: 1.day.ago)
    newest = FactoryBot.create(:tag)

    get '/data/latest'
    expect(response).to have_http_status(:ok)
    html = response.parsed_body
    expect(html.at_css('h1').text).to eq('Latest')
    expect(html.at_css('.tag-card')['href']).to eq(tag_path(newest, set: 'latest'))

    get '/data/latest.json'
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['id']).to eq(newest.id)
  end

  it 'treats an unspecified response format as the HTML collection' do
    FactoryBot.create(:tag)

    get '/data/latest', headers: { 'ACCEPT' => '*/*' }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.at_css('h1').text).to eq('Latest')
  end

  it 'routes named collections to the full archive grid' do
    tag = FactoryBot.create(:tag)
    stub_const('Tag::NYC', [tag.id])

    get '/data/nyc'
    expect(response).to have_http_status(:ok)
    html = response.parsed_body
    expect(html.at_css('h1').text).to eq('NYC')
    expect(html.at_css('.tag-card')['href']).to eq(tag_path(tag, set: 'nyc'))
    expect(html.at_css('.browse')).to be_nil
  end
end
