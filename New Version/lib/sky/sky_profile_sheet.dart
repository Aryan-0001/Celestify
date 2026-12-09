import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'observing_window.dart';
import 'sky_constellations.dart';
import 'sky_math.dart';
import 'sky_profile_catalog.dart';
import 'sky_profile_facts.dart';

String skyProfileType(SkyObject target) =>
    skyRegionKind(target.id) ??
    target.deepSkyType ??
    (target.id == 'moon'
        ? 'Natural satellite'
        : target.isPlanetary && target.id != 'sun'
        ? 'Planet'
        : 'Star');

String _catalogDescription(String type) => switch (type) {
  'Galaxy' =>
    'A system of stars, gas, and dust held together by gravity. Its catalog brightness describes the whole object, not how bright it appears at each point.',
  'Galaxy pair' || 'Galaxy triplet' || 'Galaxy group' =>
    'Several galaxies appear together here. The map marks the catalog center of the group, rather than each individual galaxy.',
  'Globular cluster' =>
    'A dense, roughly spherical swarm of stars held together by gravity. Globular clusters are often among the oldest stellar populations in a galaxy.',
  'Open cluster' =>
    'A loose group of stars born in the same region. Its members tend to spread out over time as they orbit the Milky Way.',
  'Stellar association' =>
    'A loose association of stars, typically young, that is not as tightly held together as a star cluster.',
  'Double star' =>
    'Two stars appear close together in this direction. Their apparent proximity alone does not establish that they orbit each other.',
  'Planetary nebula' =>
    'Gas expelled by an aging star glows around the hot stellar remnant. Despite its name, a planetary nebula is not a planet.',
  'Supernova remnant' =>
    'Expanding debris from an exploded star interacts with nearby gas. Different parts of the remnant may appear as shells or filaments.',
  'H II region' || 'Emission nebula' =>
    'Radiation from hot stars ionizes gas in this cloud, causing it to glow. Such clouds often lie near regions where new stars form.',
  'Reflection nebula' =>
    'Dust in this cloud scatters light from nearby stars. It need not generate visible light of its own.',
  'Dark nebula' =>
    'A dense cloud of dust and gas blocks light from stars or glowing gas behind it, appearing as a dark silhouette.',
  'Cluster with nebula' =>
    'Stars and a cloud of gas or dust are cataloged together in this field. Map coordinates mark the catalog center.',
  'Nebula' =>
    'A cloud of gas or dust in space. Some nebulae emit their own light; others reflect starlight or show up as a dark silhouette.',
  _ =>
    'A star cataloged in the HYG Stellar Database. Apparent magnitude describes brightness as seen from Earth: smaller numbers mean brighter objects.',
};

List<String> _physicalDetails(SkyObject object) {
  final au = object.distanceAu;
  final pc = object.distancePc;
  final magnitude = object.apparentMagnitude;
  final diameter = object.angularDiameterArcsec;
  final major = object.majorArcmin;
  final minor = object.minorArcmin;
  String number(double x) => x.toStringAsPrecision(3);
  return [
    if (au != null)
      object.id == 'moon'
          ? 'Distance (geocentric): ≈ ${(au * 149597870.7).round()} km'
          : 'Distance (geocentric): ≈ ${number(au)} AU',
    if (pc != null) 'Catalog distance: ≈ ${number(pc * 3.26156)} light-years',
    if (magnitude != null)
      'Apparent magnitude: ${object.isPlanetary ? '≈ ' : ''}${magnitude.toStringAsFixed(2)}',
    if (diameter != null)
      'Apparent diameter: ≈ ${diameter < 60 ? "${number(diameter)}″" : "${number(diameter / 60)}′"}',
    if (major != null && minor != null)
      'Catalog angular size: ${number(major)}′ × ${number(minor)}′'
    else if (major != null)
      'Catalog major axis: ${number(major)}′'
    else if (minor != null)
      'Catalog minor axis: ${number(minor)}′',
  ];
}

class SkyProfileSheet extends StatelessWidget {
  const SkyProfileSheet({
    super.key,
    required this.object,
    required this.frame,
    required this.paused,
    this.photoAsset,
    this.onCloseUp,
    this.onTrack,
    this.onPlan,
    this.isTracking = false,
    this.horizonWindow,
  });

  final SkyObject object;
  final SkyFrame frame;
  final bool paused;
  final String? photoAsset;
  final VoidCallback? onCloseUp, onTrack, onPlan;
  final bool isTracking;
  final ObservingWindow? horizonWindow;

  @override
  Widget build(BuildContext context) {
    final type = skyProfileType(object);
    final region = skyRegionKind(object.id);
    final fact = skyProfileFacts[object.id];
    final constellation = region == null && !object.isPlanetary
        ? skyConstellation(object.position)
        : null;
    final local = region == null ? frame.position(object) : null;
    final eq = region == null ? frame.equatorial(object) : null;
    final time = frame.instant
        .toUtc()
        .toIso8601String()
        .substring(0, 19)
        .replaceFirst('T', ' ');
    final details = _physicalDetails(object);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .86,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          type,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                        Text(
                          object.name,
                          key: const ValueKey('sky-profile-title'),
                          style: theme.textTheme.headlineSmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Close object details',
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  if (onTrack != null || onCloseUp != null) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (onTrack case final track?)
                          FilledButton.tonalIcon(
                            onPressed: track,
                            icon: Icon(
                              isTracking ? Icons.lock_open : Icons.lock_outline,
                            ),
                            label: Text(
                              isTracking
                                  ? 'Stop tracking object'
                                  : 'Track object',
                            ),
                          ),
                        if (onCloseUp case final zoom?)
                          FilledButton.tonalIcon(
                            onPressed: zoom,
                            icon: const Icon(Icons.center_focus_strong),
                            label: const Text('Close-up on map'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (photoAsset case final asset?) ...[
                    SkyCreditedPhoto(
                      asset: asset,
                      subject: object.name,
                      archival: object.isPlanetary,
                    ),
                    const SizedBox(height: 20),
                  ],
                  Text('About', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(fact?.summary ?? _catalogDescription(type)),
                  const SizedBox(height: 18),
                  Text('Where to find it', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  if (constellation != null)
                    Text('Constellation: $constellation'),
                  if (fact != null) Text(fact.location),
                  if (local != null && eq != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      local.alt < 0
                          ? 'Below your geometric horizon'
                          : 'Above your geometric horizon',
                    ),
                    Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        Text('Altitude ${local.alt.toStringAsFixed(2)}°'),
                        Text('Azimuth ${local.az.toStringAsFixed(2)}°'),
                        Text('RA ${(eq.ra / 15).toStringAsFixed(3)}h'),
                        Text('Dec ${eq.dec.toStringAsFixed(2)}°'),
                      ],
                    ),
                    Text(
                      '${paused ? 'Paused map' : 'At selection'} · $time UTC',
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      'Approximate. Azimuth is measured from north; RA/Dec are mean of date.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (details.isNotEmpty || object.alias.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text('Object data', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 6),
                    if (object.alias.isNotEmpty)
                      Text('Also listed as ${object.alias}'),
                    for (final detail in details) Text(detail),
                  ],
                  if (local != null) ...[
                    const SizedBox(height: 18),
                    Text('Rise and set', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      'Next 24 hours from map time · geometric horizon',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (horizonWindow case final window?)
                      if (window.crossings.isEmpty)
                        Text(
                          window.peak.altitude > 0
                              ? 'No rise or set in this window.'
                              : 'Stays below the horizon in this window.',
                        )
                      else
                        for (final crossing in window.crossings)
                          Text(
                            '${crossing.kind == CrossingKind.rise ? 'Rises' : 'Sets'}: '
                            '${crossing.time.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC',
                          )
                    else
                      const Text('Not available for this time window.'),
                    if (onPlan case final plan?)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: plan,
                          icon: const Icon(Icons.show_chart),
                          label: const Text('Altitude graph'),
                        ),
                      ),
                  ],
                  if (fact != null) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          if (await launchUrl(
                            Uri.parse(fact.source),
                            mode: LaunchMode.externalApplication,
                          ))
                            return;
                        } catch (_) {
                          // Keep the profile usable when offline.
                        }
                        if (context.mounted) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(
                              content: Text('Could not open the source.'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Read source'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SkyCreditedPhoto extends StatelessWidget {
  const SkyCreditedPhoto({
    super.key,
    required this.asset,
    required this.subject,
    this.archival = false,
  });
  final String asset, subject;
  final bool archival;

  @override
  Widget build(BuildContext context) {
    final credit = Text(
      '${archival ? 'Archival photo' : 'Photo'}: $skyPhotoCredit',
      style: Theme.of(context).textTheme.labelMedium,
    );
    final photo = Image.asset(
      asset,
      fit: BoxFit.contain,
      semanticLabel: 'Astrophotograph of $subject',
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 330),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: photo,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: credit,
        ),
      ],
    );
  }
}
