/*
    @preserve

    Astronomy library for JavaScript (browser and Node.js).
    https://github.com/cosinekitty/astronomy

    MIT License

    Copyright (c) 2019-2023 Don Cross <cosinekitty@gmail.com>

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
*/
// Improved Lunar Ephemeris (Brown theory, Nautical Almanac Office 1954),
// adapted from Astronomy Engine v2.1.19's CalcMoon function.
// https://github.com/cosinekitty/astronomy/blob/v2.1.19/source/js/astronomy.ts
import 'dart:math' as math;

const _tau = 2 * math.pi;
const _arcsecondsPerRadian = 180 * 3600 / math.pi;

/// Geocentric ecliptic longitude and latitude in radians (mean of date),
/// and geocentric distance in Earth equatorial radii.
(double, double, double) lunarEcliptic(double ttDays) {
  final t = ttDays / 36525, t2 = t * t;
  double sine(double cycle) => math.sin(_tau * cycle);

  final s1 = sine(.19833 + .05611 * t);
  final s2 = sine(.27869 + .04508 * t);
  final s3 = sine(.16827 - .36903 * t);
  final s4 = sine(.34734 - 5.37261 * t);
  final s5 = sine(.10498 - 5.37899 * t);
  final s6 = sine(.42681 - .41855 * t);
  final s7 = sine(.14943 - 5.37511 * t);
  final dLon0 =
      .84 * s1 + .31 * s2 + 14.27 * s3 + 7.26 * s4 + .28 * s5 + .24 * s6;
  final dL =
      2.94 * s1 + .31 * s2 + 14.27 * s3 + 9.34 * s4 + 1.12 * s5 + .83 * s6;
  final dLs = -6.40 * s1 - 1.89 * s6;
  final dF =
      .21 * s1 +
      .31 * s2 +
      14.27 * s3 -
      88.70 * s4 -
      15.30 * s5 +
      .24 * s6 -
      1.86 * s7;
  final dD = dLon0 - dLs;
  final gamma =
      -3332e-9 * sine(.59734 - 5.37261 * t) -
      539e-9 * sine(.35498 - 5.37899 * t) -
      64e-9 * sine(.39943 - 5.37511 * t);

  double angle(double base, double cycles, double rate, double corr) =>
      _tau * ((base + cycles * t + rate * t2) % 1) +
      corr / _arcsecondsPerRadian;
  final lon0 = angle(.60643382, 1336.85522467, -.00000313, dLon0);
  final f = angle(.25909118, 1342.22782980, -.00000892, dF);
  final fScale = 1.000002708 + 139.978 * gamma;
  final powers = [
    _powers(angle(.37489701, 1325.55240982, .00002565, dL), 1.000002208, 4),
    _powers(
      angle(.99312619, 99.99735956, -.00000044, dLs),
      .997504612 - .002495388 * t,
      3,
    ),
    _powers(f, fScale, 4),
    _powers(angle(.82736186, 1236.85308708, -.00000397, dD), 1, 6),
  ];

  (double, double) term(int a, int b, int c, int d) {
    (double, double) pick(int index, int exp) {
      final v = powers[index][exp.abs()];
      return exp < 0 ? (v.$1, -v.$2) : v;
    }

    return _multiply(
      _multiply(pick(0, a), pick(1, b)),
      _multiply(pick(2, c), pick(3, d)),
    );
  }

  var dLon = 0.0, dPhase = 0.0, amplitude = 0.0, sinParallax = 3422.7000;
  for (final (longitude, phase, latitude, parallax, a, b, c, d)
      in _periodicTerms) {
    final (co, si) = term(a, b, c, d);
    dLon += longitude * si;
    dPhase += phase * si;
    amplitude += latitude * co;
    sinParallax += parallax * co;
  }
  var latitudeCorrection = 0.0;
  for (final (coefficient, a, b, c, d) in _latitudeTerms) {
    latitudeCorrection += coefficient * term(a, b, c, d).$2;
  }
  dLon +=
      .82 * sine(.7736 - 62.5512 * t) +
      .31 * sine(.0466 - 125.1025 * t) +
      .35 * sine(.5785 - 25.1042 * t) +
      .66 * sine(.4591 + 1335.8075 * t) +
      .64 * sine(.3130 - 91.5680 * t) +
      1.14 * sine(.1480 + 1331.2898 * t) +
      .21 * sine(.5918 + 1056.5859 * t) +
      .44 * sine(.5784 + 1322.8595 * t) +
      .24 * sine(.2275 - 5.7374 * t) +
      .28 * sine(.2965 + 2.6929 * t) +
      .33 * sine(.3132 + 6.3368 * t);
  final phase = f + dPhase / _arcsecondsPerRadian;
  final latitudeArcsec =
      fScale * (18518.511 + 1.189 + amplitude) * math.sin(phase) -
      6.24 * math.sin(3 * phase) +
      latitudeCorrection;
  return (
    (lon0 + dLon / _arcsecondsPerRadian) % _tau,
    latitudeArcsec / _arcsecondsPerRadian,
    _arcsecondsPerRadian / (.999953253 * sinParallax),
  );
}

List<(double, double)> _powers(double angle, double scale, int size) {
  final base = (scale * math.cos(angle), scale * math.sin(angle));
  final values = <(double, double)>[(1, 0), base];
  while (values.length <= size) {
    values.add(_multiply(values.last, base));
  }
  return values;
}

(double, double) _multiply((double, double) a, (double, double) b) =>
    (a.$1 * b.$1 - a.$2 * b.$2, a.$2 * b.$1 + a.$1 * b.$2);

const _periodicTerms = <(double, double, double, double, int, int, int, int)>[
  (13.9020, 14.0600, -0.0010, 0.2607, 0, 0, 0, 4),
  (0.4030, -4.0100, 0.3940, 0.0023, 0, 0, 0, 3),
  (2369.9120, 2373.3600, 0.6010, 28.2333, 0, 0, 0, 2),
  (-125.1540, -112.7900, -0.7250, -0.9781, 0, 0, 0, 1),
  (1.9790, 6.9800, -0.4450, 0.0433, 1, 0, 0, 4),
  (191.9530, 192.7200, 0.0290, 3.0861, 1, 0, 0, 2),
  (-8.4660, -13.5100, 0.4550, -0.1093, 1, 0, 0, 1),
  (22639.5000, 22609.0700, 0.0790, 186.5398, 1, 0, 0, 0),
  (18.6090, 3.5900, -0.0940, 0.0118, 1, 0, 0, -1),
  (-4586.4650, -4578.1300, -0.0770, 34.3117, 1, 0, 0, -2),
  (3.2150, 5.4400, 0.1920, -0.0386, 1, 0, 0, -3),
  (-38.4280, -38.6400, 0.0010, 0.6008, 1, 0, 0, -4),
  (-0.3930, -1.4300, -0.0920, 0.0086, 1, 0, 0, -6),
  (-0.2890, -1.5900, 0.1230, -0.0053, 0, 1, 0, 4),
  (-24.4200, -25.1000, 0.0400, -0.3000, 0, 1, 0, 2),
  (18.0230, 17.9300, 0.0070, 0.1494, 0, 1, 0, 1),
  (-668.1460, -126.9800, -1.3020, -0.3997, 0, 1, 0, 0),
  (0.5600, 0.3200, -0.0010, -0.0037, 0, 1, 0, -1),
  (-165.1450, -165.0600, 0.0540, 1.9178, 0, 1, 0, -2),
  (-1.8770, -6.4600, -0.4160, 0.0339, 0, 1, 0, -4),
  (0.2130, 1.0200, -0.0740, 0.0054, 2, 0, 0, 4),
  (14.3870, 14.7800, -0.0170, 0.2833, 2, 0, 0, 2),
  (-0.5860, -1.2000, 0.0540, -0.0100, 2, 0, 0, 1),
  (769.0160, 767.9600, 0.1070, 10.1657, 2, 0, 0, 0),
  (1.7500, 2.0100, -0.0180, 0.0155, 2, 0, 0, -1),
  (-211.6560, -152.5300, 5.6790, -0.3039, 2, 0, 0, -2),
  (1.2250, 0.9100, -0.0300, -0.0088, 2, 0, 0, -3),
  (-30.7730, -34.0700, -0.3080, 0.3722, 2, 0, 0, -4),
  (-0.5700, -1.4000, -0.0740, 0.0109, 2, 0, 0, -6),
  (-2.9210, -11.7500, 0.7870, -0.0484, 1, 1, 0, 2),
  (1.2670, 1.5200, -0.0220, 0.0164, 1, 1, 0, 1),
  (-109.6730, -115.1800, 0.4610, -0.9490, 1, 1, 0, 0),
  (-205.9620, -182.3600, 2.0560, 1.4437, 1, 1, 0, -2),
  (0.2330, 0.3600, 0.0120, -0.0025, 1, 1, 0, -3),
  (-4.3910, -9.6600, -0.4710, 0.0673, 1, 1, 0, -4),
  (0.2830, 1.5300, -0.1110, 0.0060, 1, -1, 0, 4),
  (14.5770, 31.7000, -1.5400, 0.2302, 1, -1, 0, 2),
  (147.6870, 138.7600, 0.6790, 1.1528, 1, -1, 0, 0),
  (-1.0890, 0.5500, 0.0210, 0.0000, 1, -1, 0, -1),
  (28.4750, 23.5900, -0.4430, -0.2257, 1, -1, 0, -2),
  (-0.2760, -0.3800, -0.0060, -0.0036, 1, -1, 0, -3),
  (0.6360, 2.2700, 0.1460, -0.0102, 1, -1, 0, -4),
  (-0.1890, -1.6800, 0.1310, -0.0028, 0, 2, 0, 2),
  (-7.4860, -0.6600, -0.0370, -0.0086, 0, 2, 0, 0),
  (-8.0960, -16.3500, -0.7400, 0.0918, 0, 2, 0, -2),
  (-5.7410, -0.0400, 0.0000, -0.0009, 0, 0, 2, 2),
  (0.2550, 0.0000, 0.0000, 0.0000, 0, 0, 2, 1),
  (-411.6080, -0.2000, 0.0000, -0.0124, 0, 0, 2, 0),
  (0.5840, 0.8400, 0.0000, 0.0071, 0, 0, 2, -1),
  (-55.1730, -52.1400, 0.0000, -0.1052, 0, 0, 2, -2),
  (0.2540, 0.2500, 0.0000, -0.0017, 0, 0, 2, -3),
  (0.0250, -1.6700, 0.0000, 0.0031, 0, 0, 2, -4),
  (1.0600, 2.9600, -0.1660, 0.0243, 3, 0, 0, 2),
  (36.1240, 50.6400, -1.3000, 0.6215, 3, 0, 0, 0),
  (-13.1930, -16.4000, 0.2580, -0.1187, 3, 0, 0, -2),
  (-1.1870, -0.7400, 0.0420, 0.0074, 3, 0, 0, -4),
  (-0.2930, -0.3100, -0.0020, 0.0046, 3, 0, 0, -6),
  (-0.2900, -1.4500, 0.1160, -0.0051, 2, 1, 0, 2),
  (-7.6490, -10.5600, 0.2590, -0.1038, 2, 1, 0, 0),
  (-8.6270, -7.5900, 0.0780, -0.0192, 2, 1, 0, -2),
  (-2.7400, -2.5400, 0.0220, 0.0324, 2, 1, 0, -4),
  (1.1810, 3.3200, -0.2120, 0.0213, 2, -1, 0, 2),
  (9.7030, 11.6700, -0.1510, 0.1268, 2, -1, 0, 0),
  (-0.3520, -0.3700, 0.0010, -0.0028, 2, -1, 0, -1),
  (-2.4940, -1.1700, -0.0030, -0.0017, 2, -1, 0, -2),
  (0.3600, 0.2000, -0.0120, -0.0043, 2, -1, 0, -4),
  (-1.1670, -1.2500, 0.0080, -0.0106, 1, 2, 0, 0),
  (-7.4120, -6.1200, 0.1170, 0.0484, 1, 2, 0, -2),
  (-0.3110, -0.6500, -0.0320, 0.0044, 1, 2, 0, -4),
  (0.7570, 1.8200, -0.1050, 0.0112, 1, -2, 0, 2),
  (2.5800, 2.3200, 0.0270, 0.0196, 1, -2, 0, 0),
  (2.5330, 2.4000, -0.0140, -0.0212, 1, -2, 0, -2),
  (-0.3440, -0.5700, -0.0250, 0.0036, 0, 3, 0, -2),
  (-0.9920, -0.0200, 0.0000, 0.0000, 1, 0, 2, 2),
  (-45.0990, -0.0200, 0.0000, -0.0010, 1, 0, 2, 0),
  (-0.1790, -9.5200, 0.0000, -0.0833, 1, 0, 2, -2),
  (-0.3010, -0.3300, 0.0000, 0.0014, 1, 0, 2, -4),
  (-6.3820, -3.3700, 0.0000, -0.0481, 1, 0, -2, 2),
  (39.5280, 85.1300, 0.0000, -0.7136, 1, 0, -2, 0),
  (9.3660, 0.7100, 0.0000, -0.0112, 1, 0, -2, -2),
  (0.2020, 0.0200, 0.0000, 0.0000, 1, 0, -2, -4),
  (0.4150, 0.1000, 0.0000, 0.0013, 0, 1, 2, 0),
  (-2.1520, -2.2600, 0.0000, -0.0066, 0, 1, 2, -2),
  (-1.4400, -1.3000, 0.0000, 0.0014, 0, 1, -2, 2),
  (0.3840, -0.0400, 0.0000, 0.0000, 0, 1, -2, -2),
  (1.9380, 3.6000, -0.1450, 0.0401, 4, 0, 0, 0),
  (-0.9520, -1.5800, 0.0520, -0.0130, 4, 0, 0, -2),
  (-0.5510, -0.9400, 0.0320, -0.0097, 3, 1, 0, 0),
  (-0.4820, -0.5700, 0.0050, -0.0045, 3, 1, 0, -2),
  (0.6810, 0.9600, -0.0260, 0.0115, 3, -1, 0, 0),
  (-0.2970, -0.2700, 0.0020, -0.0009, 2, 2, 0, -2),
  (0.2540, 0.2100, -0.0030, 0.0000, 2, -2, 0, -2),
  (-0.2500, -0.2200, 0.0040, 0.0014, 1, 3, 0, -2),
  (-3.9960, 0.0000, 0.0000, 0.0004, 2, 0, 2, 0),
  (0.5570, -0.7500, 0.0000, -0.0090, 2, 0, 2, -2),
  (-0.4590, -0.3800, 0.0000, -0.0053, 2, 0, -2, 2),
  (-1.2980, 0.7400, 0.0000, 0.0004, 2, 0, -2, 0),
  (0.5380, 1.1400, 0.0000, -0.0141, 2, 0, -2, -2),
  (0.2630, 0.0200, 0.0000, 0.0000, 1, 1, 2, 0),
  (0.4260, 0.0700, 0.0000, -0.0006, 1, 1, -2, -2),
  (-0.3040, 0.0300, 0.0000, 0.0003, 1, -1, 2, 0),
  (-0.3720, -0.1900, 0.0000, -0.0027, 1, -1, -2, 2),
  (0.4180, 0.0000, 0.0000, 0.0000, 0, 0, 4, 0),
  (-0.3300, -0.0400, 0.0000, 0.0000, 3, 0, 2, 0),
];
const _latitudeTerms = <(double, int, int, int, int)>[
  (-526.069, 0, 0, 1, -2),
  (-3.352, 0, 0, 1, -4),
  (44.297, 1, 0, 1, -2),
  (-6.000, 1, 0, 1, -4),
  (20.599, -1, 0, 1, 0),
  (-30.598, -1, 0, 1, -2),
  (-24.649, -2, 0, 1, 0),
  (-2.000, -2, 0, 1, -2),
  (-22.571, 0, 1, 1, -2),
  (10.985, 0, -1, 1, -2),
];
