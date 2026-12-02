require 'rails_helper'

# Stills are attached on the server; nobody uploads to storage directly.
RSpec.describe 'Active Storage upload endpoints' do
  it 'refuses direct uploads' do
    expect do
      post '/rails/active_storage/direct_uploads',
           params: { blob: { filename: 'x.png', byte_size: 1, checksum: 'x', content_type: 'image/png' } }
    end.not_to change(ActiveStorage::Blob, :count)
    expect(response).to have_http_status(:not_found)
  end

  it 'refuses writes to disk storage' do
    put '/rails/active_storage/disk/anything', params: 'x'
    expect(response).to have_http_status(:not_found)
  end
end
