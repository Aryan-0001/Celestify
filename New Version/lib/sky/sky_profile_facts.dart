// Curated profiles for Celestify. The source links are optional and the text works offline.
typedef SkyProfileFact = ({String summary, String location, String source});

const skyProfileFacts = <String, SkyProfileFact>{
  'milky-way': (
    summary:
        "The Milky Way is the barred spiral galaxy that contains our solar system. We see its disk from inside, so its crowded stars and dark dust lanes stretch across the sky as a band rather than a single object that can fit in a telescope eyepiece.",
    location:
        "Across many constellations; the galactic centre lies in Sagittarius.",
    source: 'https://science.nasa.gov/resource/the-milky-way-galaxy/',
  ),
  'const-Orion': (
    summary:
        "Orion is a constellation, not one physical object. Its three bright Belt stars frame the familiar figure, while red Betelgeuse and blue-white Rigel mark opposite corners. The Orion Nebula is in the Sword, separate from the Belt.",
    location:
        "Near the celestial equator; start by looking for the three Belt stars.",
    source:
        'https://science.nasa.gov/universe/stories/quick-reads/discovering-the-universe-through-the-constellation-orion/',
  ),
  'ngc-NGC7635': (
    summary:
        "A hot, massive star blows a fast wind into surrounding gas, scooping out the glowing shell that gives the Bubble Nebula its name. The star sits noticeably off-centre in the bubble.",
    location: "Cassiopeia, roughly 7,000 light-years away.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-caldwell-catalog/caldwell-11/',
  ),
  'ngc-NGC6888': (
    summary:
        "The Crescent is a shell around a massive Wolf–Rayet star. Fast winds from the star are catching up with slower material it shed earlier, producing the glowing, uneven filaments.",
    location: "Cygnus, about 4,700 light-years away.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-caldwell-catalog/caldwell-27/',
  ),
  'ngc-NGC6960': (
    summary:
        "The Western Veil is one arc of the Cygnus Loop, a vast cloud of debris left by a supernova. The bright star 52 Cygni lies along the same line of sight and is a useful landmark for the thin filaments known as the Witch’s Broom.",
    location: "Cygnus, in the western part of the Veil Nebula.",
    source: 'https://esahubble.org/news/heic0006/',
  ),
  'ngc-NGC6992': (
    summary:
        "Together with NGC 6995, NGC 6992 forms the Eastern Veil, one side of a supernova remnant that spans several degrees. Its curving strands trace parts of the shock where debris from the explosion meets interstellar gas.",
    location: "Cygnus, on the east side of the Cygnus Loop.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-caldwell-catalog/caldwell-33/',
  ),
  'ngc-NGC6995': (
    summary:
        "This is an extension of the bright Eastern Veil arc, alongside NGC 6992. Its filaments belong to the Cygnus Loop, a supernova remnant, rather than a standalone star-forming cloud.",
    location: "Cygnus, on the east side of the Cygnus Loop.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-caldwell-catalog/caldwell-33/',
  ),
  'ngc-NGC6656': (
    summary:
        "Messier 22 is a globular cluster, a dense ball of old stars bound together by gravity. Its brightness makes it one of the easier globular clusters to pick out with binoculars under a dark sky.",
    location:
        "Sagittarius, toward the Milky Way’s central bulge, about 10,000 light-years away.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-messier-catalog/messier-22/',
  ),
  'ngc-NGC5236': (
    summary:
        "The Southern Pinwheel is a barred spiral galaxy that we see nearly face-on. Its spiral arms reveal dark dust lanes, blue star clusters and glowing clouds where new stars are forming.",
    location: "Hydra, about 15 million light-years away.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-messier-catalog/messier-83/',
  ),
  'leo-triplet': (
    summary:
        "The Leo Triplet contains three galaxies that fit within a single telescopic view: M65, M66 and NGC 3628. NGC 3628’s dark dust lane stands out because its disk is edge-on, while M65 and M66 are tilted enough to show spiral structure.",
    location: "Leo, near the hindquarters of the Lion.",
    source: 'https://www.eso.org/public/news/eso1126/',
  ),
  'ngc-NGC2359': (
    summary:
        "The helmet shape is a bubble driven by a hot, massive star. The star’s wind clears gas from the centre and pushes into a surrounding molecular cloud, sculpting a warped shell and protruding arcs.",
    location: "Canis Major.",
    source: 'https://www.eso.org/public/images/eso1238a/',
  ),
  'ngc-NGC2068': (
    summary:
        "Messier 78, also nicknamed Casper’s Ghost, is a reflection nebula. Its clouds shine mainly by scattering the light of young stars, unlike nearby emission nebulae that glow when their gas is energised.",
    location: "Orion, near the Belt but distinct from the Orion Nebula.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-messier-catalog/messier-78/',
  ),
  'ngc-NGC2174': (
    summary:
        "This star-forming region is full of dense knots and pillars of gas and dust. Radiation from hot young stars lights up the cloud and erodes its surface, leaving the sculpted structures visible in close-up images.",
    location: "Orion, about 6,400 light-years away.",
    source:
        'https://science.nasa.gov/asset/hubble/location-of-the-hubble-ir-detail-in-ngc-2174/',
  ),
  'ngc-NGC1976': (
    summary:
        "Messier 42 is a large, nearby stellar nursery. Hot young stars in the Trapezium illuminate the surrounding gas, which is bright enough to appear as a faint patch to the unaided eye under dark skies.",
    location: "Orion’s Sword, south of the three Belt stars.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-messier-catalog/messier-42/',
  ),

  'moon': (
    summary:
        "The Moon is Earth’s only natural satellite. Its changing phase comes from seeing different portions of its sunlit half as it orbits Earth; dark lava plains and bright, cratered highlands shape the face familiar from Earth.",
    location:
        "Orbits Earth at an average distance of about 384,400 km. Its sky position and phase change.",
    source: 'https://science.nasa.gov/moon/facts/',
  ),
  'ngc-NGC224': (
    summary:
        "Messier 31 is the nearest large spiral galaxy to the Milky Way. Under a dark sky you may see its bright core as a smudge with the unaided eye; photographs reveal dust lanes stretching far beyond it.",
    location: "Andromeda, about 2.5 million light-years away.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-messier-catalog/messier-31/',
  ),
  'ngc-NGC891': (
    summary:
        "This spiral galaxy is seen almost exactly edge-on. A thick lane of dust cuts through its glowing disk and central bulge, giving it a striking profile that hints at how our own galaxy might look from outside.",
    location: "Andromeda, around 35 million light-years away.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-caldwell-catalog/caldwell-23/',
  ),
  'sun': (
    summary:
        "Our star is a sphere of hot plasma. Fusion in its core supplies the light and heat that reach Earth, and the Sun’s gravity holds the solar system together. Never look directly at it through unfiltered optics.",
    location:
        "At the centre of the solar system; about 150 million km from Earth on average.",
    source: 'https://science.nasa.gov/sun/facts/',
  ),
  'ngc-NGC2903': (
    summary:
        "NGC 2903 is a barred spiral galaxy with prominent arms and a busy central region. Hubble observations reveal bright young star clusters around a ring near the nucleus.",
    location: "Leo, tens of millions of light-years away.",
    source: 'https://esahubble.org/news/heic0102/',
  ),
  'ngc-NGC2392': (
    summary:
        "The Lion Nebula is a planetary nebula; it comes from a dying star, not a planet. Ultraviolet light from the hot centre makes the ejected gas shine, and a fast stellar wind has helped shape the nested shells.",
    location: "Gemini, around 5,000 light-years away.",
    source:
        'https://science.nasa.gov/mission/hubble/science/explore-the-night-sky/hubble-caldwell-catalog/caldwell-39/',
  ),
  'barnard-33': (
    summary:
        "Barnard 33 is a dense, dark cloud whose silhouette resembles a horse’s head. It stands out because it blocks light from the glowing gas of IC 434 behind it; the silhouette and the background nebula are not the same object.",
    location: "Orion, just south of Alnitak at one end of Orion’s Belt.",
    source: 'https://science.nasa.gov/asset/hubble/the-horsehead-nebula/',
  ),
  'mercury': (
    summary:
        "Mercury is the smallest planet and the closest to the Sun. Its rocky surface is heavily cratered, and its very thin exosphere does little to hold heat between day and night.",
    location:
        "First planet from the Sun; from Earth it stays near the Sun in the sky.",
    source: 'https://science.nasa.gov/mercury/facts/',
  ),
  'venus': (
    summary:
        "Venus is a rocky world wrapped in thick clouds. Its carbon dioxide atmosphere traps enough heat to make the surface hotter than Mercury’s, even though Venus is farther from the Sun.",
    location:
        "Second planet from the Sun; commonly seen as a bright morning or evening object.",
    source: 'https://science.nasa.gov/venus/facts/',
  ),
  'mars': (
    summary:
        "Iron-rich dust gives this rocky planet its reddish colour. Mars has giant volcanoes and deep canyons, and evidence that liquid water flowed across parts of its surface long ago.",
    location: "Fourth planet from the Sun.",
    source: 'https://science.nasa.gov/mars/facts/',
  ),
  'jupiter': (
    summary:
        "Jupiter is the largest planet in our solar system. Bands of cloud wrap around the gas giant, and the Great Red Spot is a long-lived storm on a scale larger than Earth.",
    location: "Fifth planet from the Sun.",
    source: 'https://science.nasa.gov/jupiter/facts/',
  ),
  'saturn': (
    summary:
        "Saturn’s broad rings are made mostly of pieces of ice and rock orbiting the planet. They are separated into bands and gaps, and their apparent tilt changes as Earth and Saturn move around the Sun.",
    location: "Sixth planet from the Sun.",
    source: 'https://science.nasa.gov/saturn/facts/',
  ),
  'uranus': (
    summary:
        "Uranus is an ice giant whose methane absorbs red light, giving it a blue-green appearance. It rotates with such a large axial tilt that it effectively rolls on its side around the Sun.",
    location: "Seventh planet from the Sun.",
    source: 'https://science.nasa.gov/uranus/facts/',
  ),
  'neptune': (
    summary:
        "Neptune is an ice giant with methane in its atmosphere and exceptionally fast winds. It is too faint for ordinary naked-eye viewing, so you need optical aid and a good chart.",
    location: "Eighth and farthest major planet from the Sun.",
    source: 'https://science.nasa.gov/neptune/facts/',
  ),
  'hyg-32263': (
    summary:
        "Sirius A is the brightest star in Earth’s night sky, in part because it is close to us. It shares a system with Sirius B, a much fainter white dwarf that is difficult to spot in the glare.",
    location: "Canis Major, 8.6 light-years away.",
    source:
        'https://science.nasa.gov/asset/hubble/the-dog-star-sirius-and-its-tiny-companion/',
  ),
  'hyg-11734': (
    summary:
        "Polaris is close to the north celestial pole, so it appears nearly stationary while other northern stars circle it. The two stars on the outer edge of the Big Dipper’s bowl point roughly toward Polaris.",
    location: "Ursa Minor, at the end of the Little Dipper’s handle.",
    source:
        'https://science.nasa.gov/solar-system/skywatching/what-is-the-north-star-and-how-do-you-find-it/',
  ),
};
