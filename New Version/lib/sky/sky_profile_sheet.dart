import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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

class SkyProfileSheet extends StatelessWidget {
  const SkyProfileSheet({
    super.key,
    required this.object,
    required this.frame,
    required this.paused,
    this.photoAsset,
    this.onCloseUp,
  });

  final SkyObject object;
  final SkyFrame frame;
  final bool paused;
  final String? photoAsset;
  final VoidCallback? onCloseUp;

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
                  if (object.alias.isNotEmpty ||
                      (!object.isPlanetary && object.magnitude.isFinite)) ...[
                    const SizedBox(height: 14),
                    if (object.alias.isNotEmpty)
                      Text('Also listed as ${object.alias}'),
                    if (!object.isPlanetary && object.magnitude.isFinite)
                      Text(
                        'Apparent magnitude ${object.magnitude.toStringAsFixed(2)}',
                      ),
                  ],
                  if (onCloseUp != null || fact != null) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (onCloseUp case final zoom?)
                          FilledButton.tonalIcon(
                            onPressed: zoom,
                            icon: const Icon(Icons.center_focus_strong),
                            label: const Text('Close-up on map'),
                          ),
                        if (fact != null)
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
                                ScaffoldMessenger.maybeOf(
                                  context,
                                )?.showSnackBar(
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
    this.onMap = false,
  });
  final String asset, subject;
  final bool archival, onMap;

  @override
  Widget build(BuildContext context) {
    final credit = Text(
      '${archival ? 'Archival photo' : 'Photo'}: $skyPhotoCredit',
      textAlign: onMap ? TextAlign.center : TextAlign.start,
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
      crossAxisAlignment: onMap
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        if (onMap)
          Expanded(child: photo)
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 330),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: photo,
            ),
          ),
        Padding(
          padding: EdgeInsets.symmetric(
            vertical: onMap ? 3 : 6,
            horizontal: onMap ? 4 : 0,
          ),
          child: credit,
        ),
      ],
    );
  }
}
