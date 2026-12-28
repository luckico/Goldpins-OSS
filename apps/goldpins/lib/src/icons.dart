// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';

/// The one icon set of the interface: Material Symbols Sharp (Apache-2.0, assets/fonts/material-symbols), square
/// ends to match the cut corners. Weight and fill are font axes, set by [theme] and per [Icon].
abstract final class GoldpinsIcons {
  static const _family = 'MaterialSymbolsSharp';

  /// Applied at the app's root. Selected navigation passes `fill: 1`.
  static const theme = IconThemeData(fill: 0, weight: 300, grade: 0, opticalSize: 20);

  static const IconData add = IconData(0xe145, fontFamily: _family); // add
  static const IconData back = IconData(0xe5c4, fontFamily: _family); // arrow_back
  static const IconData batch = IconData(0xf31e, fontFamily: _family); // wand_stars
  static const IconData viewGrid = IconData(0xe5c3, fontFamily: _family); // apps
  static const IconData viewList = IconData(0xf101, fontFamily: _family); // table_rows
  static const IconData boxes = IconData(0xe9b0, fontFamily: _family); // grid_view
  static const IconData caretDown = IconData(0xe313, fontFamily: _family); // keyboard_arrow_down
  static const IconData caretUp = IconData(0xe316, fontFamily: _family); // keyboard_arrow_up
  static const IconData check = IconData(0xe5ca, fontFamily: _family); // check
  static const IconData checkCircle = IconData(0xe86c, fontFamily: _family); // check_circle
  static const IconData close = IconData(0xe14c, fontFamily: _family); // close
  static const IconData copy = IconData(0xe14d, fontFamily: _family); // content_copy
  static const IconData creature = IconData(0xeb37, fontFamily: _family); // contrast
  static const IconData data = IconData(0xead3, fontFamily: _family); // data_object
  static const IconData database = IconData(0xf20e, fontFamily: _family); // database
  static const IconData cheats = IconData(0xe021, fontFamily: _family); // gamepad
  static const IconData delete = IconData(0xe872, fontFamily: _family); // delete
  static const IconData download = IconData(0xe171, fontFamily: _family); // download
  static const IconData edit = IconData(0xe150, fontFamily: _family); // edit
  static const IconData egg = IconData(0xeacc, fontFamily: _family); // egg
  static const IconData sort = IconData(0xe164, fontFamily: _family); // sort
  static const IconData male = IconData(0xe58e, fontFamily: _family); // male
  static const IconData female = IconData(0xe590, fontFamily: _family); // female
  static const IconData empty = IconData(0xe156, fontFamily: _family); // inbox
  static const IconData error = IconData(0xe000, fontFamily: _family); // error
  static const IconData export = IconData(0xf3b2, fontFamily: _family); // file_export
  static const IconData file = IconData(0xe873, fontFamily: _family); // description
  static const IconData fix = IconData(0xe869, fontFamily: _family); // build
  static const IconData forward = IconData(0xe5c8, fontFamily: _family); // arrow_forward
  static const IconData gift = IconData(0xef91, fontFamily: _family); // featured_seasonal_and_gifts
  static const IconData history = IconData(0xe28e, fontFamily: _family); // history
  static const IconData info = IconData(0xe88e, fontFamily: _family); // info
  static const IconData legal = IconData(0xe031, fontFamily: _family); // verified
  static const IconData link = IconData(0xe157, fontFamily: _family); // link
  static const IconData lock = IconData(0xe88d, fontFamily: _family); // lock
  static const IconData memory = IconData(0xe322, fontFamily: _family); // memory
  static const IconData modules = IconData(0xe9b0, fontFamily: _family); // grid_view
  static const IconData more = IconData(0xe5d3, fontFamily: _family); // more_horiz
  static const IconData moreVertical = IconData(0xe5d4, fontFamily: _family); // more_vert
  static const IconData next = IconData(0xe409, fontFamily: _family); // chevron_right
  static const IconData openFolder = IconData(0xe2c8, fontFamily: _family); // folder_open
  static const IconData paste = IconData(0xe14f, fontFamily: _family); // content_paste
  static const IconData picker = IconData(0xe5d7, fontFamily: _family); // unfold_more
  static const IconData play = IconData(0xe037, fontFamily: _family); // play_arrow
  static const IconData power = IconData(0xe8ac, fontFamily: _family); // power_settings_new
  static const IconData previous = IconData(0xe408, fontFamily: _family); // chevron_left
  static const IconData redo = IconData(0xe15a, fontFamily: _family); // redo
  static const IconData refresh = IconData(0xe5d5, fontFamily: _family); // refresh
  static const IconData remove = IconData(0xe15b, fontFamily: _family); // remove
  static const IconData save = IconData(0xe161, fontFamily: _family); // save
  static const IconData search = IconData(0xe8b6, fontFamily: _family); // search
  static const IconData settings = IconData(0xe429, fontFamily: _family); // tune
  static const IconData shiny = IconData(0xe65f, fontFamily: _family); // auto_awesome
  static const IconData tools = IconData(0xe869, fontFamily: _family); // build
  static const IconData trainer = IconData(0xea67, fontFamily: _family); // badge
  static const IconData undo = IconData(0xe166, fontFamily: _family); // undo
  static const IconData warning = IconData(0xe002, fontFamily: _family); // warning
  static const IconData workbench = IconData(0xe66b, fontFamily: _family); // space_dashboard
  static const IconData filter = IconData(0xe152, fontFamily: _family); // filter_list
  static const IconData flag = IconData(0xe153, fontFamily: _family); // flag
  static const IconData help = IconData(0xe887, fontFamily: _family); // help
  static const IconData select = IconData(0xe834, fontFamily: _family); // check_box
  static const IconData selectAll = IconData(0xe162, fontFamily: _family); // select_all
  static const IconData trophy = IconData(0xe71a, fontFamily: _family); // trophy
  static const IconData archive = IconData(0xeb2c, fontFamily: _family); // folder_zip
  static const IconData moveTo = IconData(0xe0c3, fontFamily: _family); // swap_vert
}
