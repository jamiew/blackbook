require 'rails_helper'
require Rails.root.join('lib/gml_fingerprint')

RSpec.describe GmlFingerprint do
  let(:gml) do
    <<~GML
      <GML><tag><drawing><stroke>
        <pt><x>0.1</x><y>0.2</y><time>0</time></pt>
        <pt><x>0.3</x><y>0.4</y><time>1</time></pt>
      </stroke></drawing></tag></GML>
    GML
  end

  it 'identifies a drawing independently of its filename and timing' do
    changed = gml.sub('<GML>', '<GML><!-- renamed -->').sub('<time>1</time>', '<time>99</time>')
    expect(described_class.call(changed)).to eq(described_class.call(gml))
  end

  it 'ignores incomplete points and differences in decimal notation' do
    equivalent = gml.sub('<x>0.1</x>', '<x>0.100000</x>')
                    .sub('</stroke>', '<pt><x>bad</x><y>1</y></pt><pt><y>1</y></pt></stroke>')
    expect(described_class.call(equivalent)).to eq(described_class.call(gml))
  end

  it 'separates drawings that differ' do
    moved = gml.sub('<x>0.3</x>', '<x>0.9</x>')
    expect(described_class.call(moved)).not_to eq(described_class.call(gml))
  end

  it 'returns nil for empty or malformed GML' do
    expect(described_class.call('<GML><tag><drawing>')).to be_nil
    expect(described_class.call('')).to be_nil
  end
end
