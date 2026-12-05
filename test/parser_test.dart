import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kidtube/models.dart';
import 'package:kidtube/services/youtube_service.dart';

const ch = ApprovedChannel(id: 'UCPlwvN0w4qFSP1FllALB92w', title: 'Numberblocks');

void main() {
  test('parseDuration', () {
    expect(YoutubeService.parseDuration('1:20:29'), 4829);
    expect(YoutubeService.parseDuration('4:05'), 245);
    expect(YoutubeService.parseDuration('LIVE'), 0);
    expect(YoutubeService.parseDuration(null), 0);
  });

  test('extractInitialData + parses lockup, shorts and legacy renderers', () {
    final data = {
      'contents': [
        {
          'lockupViewModel': {
            'contentId': 'grg2RYdqsN0',
            'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
            'contentImage': {
              'thumbnailViewModel': {
                'overlays': [
                  {
                    'thumbnailBottomOverlayViewModel': {
                      'badges': [
                        {'thumbnailBadgeViewModel': {'text': '1:20:29'}}
                      ]
                    }
                  }
                ]
              }
            },
            'metadata': {
              'lockupMetadataViewModel': {
                'title': {'content': 'Holiday Special'},
                'metadata': {
                  'contentMetadataViewModel': {
                    'metadataRows': [
                      {
                        'metadataParts': [
                          {'text': {'content': '44K'}},
                          {'text': {'content': '6h ago'}}
                        ]
                      }
                    ]
                  }
                }
              }
            }
          }
        },
        {
          'lockupViewModel': {'contentId': 'PLxxxxxxxx', 'contentType': 'LOCKUP_CONTENT_TYPE_PLAYLIST'}
        },
        {
          'shortsLockupViewModel': {
            'onTap': {
              'innertubeCommand': {'reelWatchEndpoint': {'videoId': 'Jti_Px5Kxk4'}}
            },
            'overlayMetadata': {
              'primaryText': {'content': 'Count the baubles'},
              'secondaryText': {'content': '532K views'}
            }
          }
        },
        {
          'videoRenderer': {
            'videoId': 'abcdefghijk',
            'title': {
              'runs': [
                {'text': 'Old style'}
              ]
            },
            'lengthText': {'simpleText': '3:10'}
          }
        },
      ]
    };
    final html = '<script>var ytInitialData = ${jsonEncode(data)};</script>';
    final parsed = YoutubeService.extractInitialData(html)!;
    final vids = YoutubeService.parseChannelTab(parsed, ch, isShorts: false);

    expect(vids.map((v) => v.id), ['grg2RYdqsN0', 'Jti_Px5Kxk4', 'abcdefghijk']);
    expect(vids[0].title, 'Holiday Special');
    expect(vids[0].durationSec, 4829);
    expect(vids[0].meta, '44K · 6h ago');
    expect(vids[0].isShort, false);
    expect(vids[1].isShort, true);
    expect(vids[1].title, 'Count the baubles');
    expect(vids[2].durationSec, 190);
    expect(vids.every((v) => v.channelId == ch.id), true);
  });

  test('VideoItem json round trip', () {
    const v = VideoItem(
        id: 'grg2RYdqsN0', title: 't', channelId: 'c', channelTitle: 'n', durationSec: 65, isShort: true);
    final r = VideoItem.fromJson(v.toJson());
    expect(r.id, v.id);
    expect(r.isShort, true);
    expect(r.durationLabel, '1:05');
  });
}
