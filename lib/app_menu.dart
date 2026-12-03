import 'package:flutter/material.dart';

import 'display_settings.dart';
import 'icons.dart';
import 'laws.dart';
import 'lists.dart';
import 'mitpruefen.dart';
import 'my_votes.dart';

/// Eintrag im Menü oben rechts, überall gleich gesetzt.
PopupMenuItem<String> menuEntry(String value, IconData icon, String title,
        {bool enabled = true}) =>
    PopupMenuItem<String>(
      value: value,
      enabled: enabled,
      child: ListTile(
        title: Text(title),
        visualDensity: VisualDensity.compact,
        leading: Icon(icon),
      ),
    );

/// Nachschlagen: in jedem Menü als erste Gruppe in dieser Reihenfolge.
List<PopupMenuEntry<String>> referenceMenuItems({bool aid = true}) => [
      if (aid) menuEntry('show_aid', AppIcons.book, 'Hilfsmittel'),
      lawsMenuItem,
      listsMenuItem,
    ];

/// Einträge, die in mehreren Menüs gleich wirken. true, wenn [value]
/// hier behandelt wurde.
bool handleCommonMenuEntry(BuildContext context, String value) {
  switch (value) {
    case 'show_aid':
      Navigator.of(context).pushNamed('/aid');
    case 'show_laws':
      openLaws(context);
    case 'show_lists':
      openLists(context);
    case 'display_settings':
      showDisplaySettings(context);
    case 'my_votes':
      openMyVotes(context);
    case 'mitpruefen':
      openCheckExplanations(context);
    default:
      return false;
  }
  return true;
}
