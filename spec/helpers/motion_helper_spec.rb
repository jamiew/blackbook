require 'rails_helper'

RSpec.describe MotionHelper, type: :helper do
  def motion_tag(*strokes, root: 'gml', sections: false)
    stroke_xml = strokes.map do |points|
      body = points.map do |x, y, time|
        values = { x: x, y: y, time: time }.filter_map do |key, value|
          "<#{key}>#{ERB::Util.html_escape(value)}</#{key}>" unless value.nil?
        end.join
        "<pt>#{values}</pt>"
      end.join
      "<stroke>#{body}</stroke>"
    end
    drawing = if sections
                stroke_xml.map { |stroke| "<drawing>#{stroke}</drawing>" }.join
              else
                "<drawing>#{stroke_xml.join}</drawing>"
              end
    # Seed the same parsed cache used by Tag, without persisting archive data.
    Tag.new.tap do |tag|
      tag.instance_variable_set(:@gml_hash, Hash.from_xml("<#{root}><tag>#{drawing}</tag></#{root}>"))
    end
  end

  describe '#motion_profile' do
    it 'uses the drawing diagonal as its distance unit' do
      profile = helper.motion_profile(motion_tag([[0, 0, 0], [3, 4, 2]]))

      expect(profile[:seconds]).to eq(2.0)
      expect(profile[:speeds].length).to eq(48)
      expect(profile[:speeds]).to all(be_within(1e-10).of(0.5))
      expect(profile[:peak]).to be_within(1e-10).of(0.5)
    end

    it 'keeps the same speeds when the drawing is translated and uniformly scaled' do
      small = helper.motion_profile(motion_tag([[0, 0, 0], [3, 4, 2]]))
      large = helper.motion_profile(motion_tag([[100, -50, 0], [130, -10, 2]]))

      expect(large[:speeds]).to eq(small[:speeds])
    end

    it 'preserves changes in motion and measured stationary intervals' do
      profile = helper.motion_profile(motion_tag([[0, 0, 0], [1, 0, 1], [1, 0, 2]]))

      expect(profile[:speeds].first(24)).to all(be_within(1e-10).of(1.0))
      expect(profile[:speeds].last(24)).to all(eq(0.0))
    end

    it 'weights a bin by time when sample boundaries fall inside it' do
      profile = helper.motion_profile(motion_tag([[0, 0, 0], [1, 0, 0.5], [1, 0, 48]]))

      expect(profile[:speeds].first).to be_within(1e-10).of(1.0)
      expect(profile[:speeds].drop(1)).to all(eq(0.0))
    end

    it 'never includes the distance or pause between pen-up strokes' do
      profile = helper.motion_profile(motion_tag([[0, 0, 0], [1, 0, 1]], [[99, 0, 20], [100, 0, 21]]))

      expect(profile[:seconds]).to eq(2.0)
      expect(profile[:speeds]).to all(be_within(1e-10).of(0.01))
      expect(profile[:omitted]).to eq(0)
    end

    it 'uses local time differences when timestamps restart at each stroke' do
      profile = helper.motion_profile(motion_tag([[0, 0, 0], [1, 0, 1]], [[1, 0, 0], [0, 0, 1]]))

      expect(profile[:seconds]).to eq(2.0)
      expect(profile[:speeds]).to all(be_within(1e-10).of(1.0))
      expect(profile[:omitted]).to eq(0)
    end

    it 'omits repeated and backward intervals rather than repairing their timing' do
      profile = helper.motion_profile(motion_tag([[0, 0, 0], [1, 0, 1], [2, 0, 1], [3, 0, 0], [4, 0, 1]]))

      expect(profile[:seconds]).to eq(2.0)
      expect(profile[:speeds]).to all(be_within(1e-10).of(0.25))
      expect(profile[:omitted]).to eq(2)
    end

    it 'does not turn missing or unreadable timestamps into zero' do
      [nil, 'bad', 'NaN', 'Infinity', '-1'].each do |time|
        profile = helper.motion_profile(motion_tag([[0, 0, 0], [1, 0, time], [2, 0, 2], [3, 0, 3]]))

        expect(profile[:seconds]).to eq(1.0)
        expect(profile[:speeds]).to all(be_within(1e-10).of(1.0 / 3))
        expect(profile[:omitted]).to eq(2)
      end
    end

    it 'does not bridge invalid coordinates or count them toward drawing bounds' do
      [nil, 'bad', 'NaN', 'Infinity'].each do |coordinate|
        profile = helper.motion_profile(motion_tag([[0, 0, 0], [coordinate, 9000, 1], [2, 0, 2], [3, 0, 3]]))

        expect(profile[:seconds]).to eq(1.0)
        expect(profile[:speeds]).to all(be_within(1e-10).of(1.0 / 3))
        expect(profile[:omitted]).to eq(2)
      end
    end

    it 'keeps sub-millisecond timestamps rather than using rounded playback data' do
      profile = helper.motion_profile(motion_tag([[0, 0, 0], [1, 0, 0.00001]]))

      expect(profile[:seconds]).to eq(0.00001)
      expect(profile[:peak]).to be_within(1e-5).of(100_000)
    end

    it 'reads all drawing sections and uppercase GML roots' do
      tag = motion_tag([[0, 0, 0], [1, 0, 1]], [[1, 0, 0], [0, 0, 1]], root: 'GML', sections: true)
      profile = helper.motion_profile(tag)

      expect(profile[:seconds]).to eq(2.0)
      expect(profile[:speeds]).to all(be_within(1e-10).of(1.0))
    end

    it 'returns no chart for empty, single-point, or entirely untimed tags' do
      [motion_tag, motion_tag([[1, 2, 0]]), motion_tag([[0, 0, nil], [1, 1, nil]])].each do |tag|
        expect(helper.motion_profile(tag)[:speeds]).to be_empty
      end
    end

    it 'returns measured zero speed for a stationary timed capture' do
      profile = helper.motion_profile(motion_tag([[1, 2, 0], [1, 2, 1]]))

      expect(profile[:seconds]).to eq(1.0)
      expect(profile[:speeds]).to eq(Array.new(48, 0.0))
      expect(profile[:peak]).to eq(0.0)
    end

    it 'refuses unrepresentable coordinate or timing ranges' do
      tags = [motion_tag([[-1e308, 0, 0], [1e308, 0, 1]]),
              motion_tag([[0, 0, 0], [1, 0, 1e308]], [[0, 0, 0], [1, 0, 1e308]])]
      tags.each { |tag| expect(helper.motion_profile(tag)[:speeds]).to be_empty }
    end

    it 'bounds output independently of the number of samples' do
      profile = helper.motion_profile(motion_tag((0..200).map { |index| [index, 0, index] }))

      expect(profile[:speeds].length).to eq(48)
      expect(profile[:seconds]).to eq(200.0)
    end
  end

  describe 'tags/_motion' do
    it 'renders a read-only accessible SVG with units and timing limitations' do
      html = helper.render(partial: 'tags/motion', locals: { tag: motion_tag([[0, 0, 0], [1, 0, 1]]) })
      fragment = Nokogiri::HTML.fragment(html)
      svg = fragment.at_css('svg')

      expect(svg['role']).to eq('img')
      svg['aria-labelledby'].split.each { |id| expect(fragment.at_css("##{id}")).to be_present }
      expect(fragment.css('rect').length).to eq(48)
      expect(fragment.css('button, input, script, a')).to be_empty
    end

    it 'explains empty and partial captures without drawing fake data' do
      empty = Nokogiri::HTML.fragment(helper.render(partial: 'tags/motion', locals: { tag: motion_tag([[0, 0, 0]]) }))
      partial_tag = motion_tag([[0, 0, 0], [1, 0, 0], [2, 0, 1]])
      partial = Nokogiri::HTML.fragment(helper.render(partial: 'tags/motion', locals: { tag: partial_tag }))

      expect(empty.css('svg')).to be_empty
      expect(empty.text).to include('Not enough reliable timed points')
      expect(partial.at_css('.motion-profile__warning').text).to include('1 interval omitted')
    end
  end
end
