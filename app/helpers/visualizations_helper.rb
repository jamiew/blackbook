module VisualizationsHelper
  GALLERIES = {
    'Tag ASCII' => {
      credit: 'Sergio Illán · Graffiti Analysis data by Evan Roth', source: 'https://tagascii.sergioillan.es/',
      cc: true,
      images: { 'tag-ascii' => 'Tag ASCII’s carousel of hanging prints',
                'tag-ascii-katsu' => 'KATSU’s tag in the trace viewer',
                'tag-ascii-index' => 'The artist index and its grid of ASCII prints' }
    },
    'Fat Tag Deluxe - Katsu Edition' => {
      credit: 'Theo Watson · F.A.T. Lab', source: 'https://fffff.at/fattag-deluxe-katsu-edition/',
      images: { 'fat-tag-katsu' => 'Red paint dripping down a shutter',
                'fat-tag-van' => 'A black tag drawn over a police van',
                'fat-tag-wall' => 'A tag on the Great Wall of China' }
    },
    'Graffiti Analysis 2.0: DustTag' => {
      credit: 'Evan Roth · Graffiti Analysis', source: 'https://archive.evan-roth.com/www/sites/graffitianalysis.com/iphone/',
      cc: true,
      images: { 'dusttag-frite' => 'DustTag playback on an iPhone', 'dusttag-options' => 'DustTag’s drawing options',
                'dusttag-upload' => 'Uploading a drawing to 000000book' }
    },
    'Graffiti Analysis' => {
      credit: 'Evan Roth · Graffiti Analysis', source: 'https://archive.evan-roth.com/www/sites/graffitianalysis.com/',
      cc: true,
      images: { 'ga-jonone' => 'JonOne’s strokes and ink particles', 'ga-cost' => 'COST’s tag in motion',
                'ga-tomsta' => 'TOMSTA’s tag in motion' }
    },
    'EyeWriter' => {
      credit: 'The EyeWriter Project', source: 'https://eyewriter.org/',
      images: { 'eyewriter-glasses' => 'Eye-tracking glasses in front of a TEMPT tag',
                'eyewriter-drawing' => 'A drawing on the gallery wall',
                'eyewriter-projection' => 'A nighttime projection across the water' }
    },
    'canvasplayer' => {
      credit: 'Jamie Wilkinson · canvasplayer', source: 'https://jamiew.github.io/canvasplayer/',
      images: { 'canvasplayer' => 'The browser player and its playback controls' }
    },
    'GMLStenciler' => {
      credit: 'Charlie and Golan Levin · Flong', source: 'https://www.flong.com/archive/blog/2010/gml-stenciler/',
      cc: true,
      images: { 'stencil-bridges' => 'Connecting the stencil’s islands',
                'stencil-cutter' => 'Laser cutting the stencil',
                'stencil-painted' => 'The finished stencil and painted tag' }
    },
    'GML->DXF Converter' => {
      credit: 'Golan Levin · F.A.T. Lab', source: 'https://fffff.at/gml-robotagger/',
      images: { 'robotagger' => 'A marker mounted on the RoboTagger arm' }
    },
    '000000bot' => {
      credit: '000000bot · More robo-mayhem', source: 'https://000000bot.wordpress.com/2010/04/06/more-robo-mayhem/',
      images: { '000000bot' => 'A pen drawing on the robot’s work surface' }
    },
    'PrintBot' => {
      credit: 'recyclism · TEMPT + EyeWriter + PrintBall', source: 'https://vimeo.com/10032664',
      images: { 'printbot' => 'PrintBall painting a TEMPT tag on a wall' }
    }
  }.freeze

  def app_photo(file)
    "/images/apps/archive/#{file}.webp"
  end
end
