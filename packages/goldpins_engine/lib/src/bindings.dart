// SPDX-License-Identifier: GPL-3.0-or-later
//
// Raw C ABI (technical design §4.1). Use GoldpinsEngine instead.
@DefaultAsset('package:goldpins_engine/src/bindings.dart')
library;

import 'dart:ffi';

@Native<Pointer<Uint8> Function()>(symbol: 'sp_version')
external Pointer<Uint8> spVersion();

@Native<Pointer<Uint8> Function()>(symbol: 'sp_list_modules')
external Pointer<Uint8> spListModules();

@Native<Pointer<Uint8> Function(Pointer<Uint8>, Int32, Pointer<Uint8>)>(symbol: 'sp_identify')
external Pointer<Uint8> spIdentify(Pointer<Uint8> data, int len, Pointer<Uint8> hintsJson);

@Native<Pointer<Uint8> Function(Pointer<Uint8>, Int32, Pointer<Uint8>, Pointer<Uint8>)>(symbol: 'sp_open')
external Pointer<Uint8> spOpen(Pointer<Uint8> data, int len, Pointer<Uint8> module, Pointer<Uint8> hintsJson);

@Native<Pointer<Uint8> Function(Int64)>(symbol: 'sp_close')
external Pointer<Uint8> spClose(int handle);

@Native<Pointer<Uint8> Function(Int64, Pointer<Uint8>)>(symbol: 'sp_call')
external Pointer<Uint8> spCall(int handle, Pointer<Uint8> requestJson);

@Native<Pointer<Uint8> Function(Int64, Pointer<Pointer<Uint8>>, Pointer<Int32>)>(symbol: 'sp_serialize')
external Pointer<Uint8> spSerialize(int handle, Pointer<Pointer<Uint8>> outData, Pointer<Int32> outLen);

@Native<Pointer<Uint8> Function(Pointer<Uint8>)>(symbol: 'sp_set_language')
external Pointer<Uint8> spSetLanguage(Pointer<Uint8> code);

@Native<Void Function(Pointer<Void>)>(symbol: 'sp_free')
external void spFree(Pointer<Void> p);
