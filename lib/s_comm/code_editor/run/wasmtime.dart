// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The functions keep the names they have in C.
// ignore_for_file: non_constant_identifier_names

/// The parts of Wasmtime's C API (51.0.0) that running programs takes.
/// hook/build.dart adds the library to the app.
library;

import 'dart:ffi';

typedef Name = Pointer<Char>;
typedef Handle = Pointer<Void>;
typedef Out = Pointer<Handle>;

/// A `wasm_byte_vec_t`, which `wasm_valtype_vec_t` is laid out like too.
final class ByteVec extends Struct {
  @Size()
  external int size;
  external Pointer<Uint8> data;
}

/// A `wasmtime_extern_t`. [of] holds a `wasmtime_func_t` or
/// `wasmtime_memory_t`, which are passed on as they are.
final class Extern extends Struct {
  @Uint8()
  external int kind;
  @Array(3)
  external Array<Uint64> of;
}

/// The [Extern.kind] of a memory.
const externMemory = 3;

/// `WASMTIME_TRAP_CODE_INTERRUPT`, for a run that was stopped.
const trapInterrupt = 10;

/// An argument or result takes 16 bytes.
typedef HostFunction =
    Handle Function(Handle data, Handle caller, Pointer<Int64> args, Size n);

@Native<Handle Function()>()
external Handle wasm_config_new();
@Native<Void Function(Handle, Bool)>()
external void wasmtime_config_epoch_interruption_set(Handle config, bool on);
@Native<Handle Function(Handle)>()
external Handle wasm_engine_new_with_config(Handle config);
@Native<Void Function(Handle)>()
external void wasmtime_engine_increment_epoch(Handle engine);

@Native<Handle Function(Handle, Pointer<Uint8>, Size, Out)>()
external Handle wasmtime_module_new(
  Handle engine,
  Pointer<Uint8> wasm,
  int size,
  Out module,
);
@Native<Handle Function(Handle, Pointer<ByteVec>)>()
external Handle wasmtime_module_serialize(Handle module, Pointer<ByteVec> out);
@Native<Handle Function(Handle, Name, Out)>()
external Handle wasmtime_module_deserialize_file(
  Handle engine,
  Name path,
  Out module,
);

@Native<Handle Function(Handle, Handle, Handle)>()
external Handle wasmtime_store_new(
  Handle engine,
  Handle data,
  Handle finalizer,
);
@Native<Handle Function(Handle)>()
external Handle wasmtime_store_context(Handle store);
@Native<Void Function(Handle, Int64, Int64, Int64, Int64, Int64)>()
external void wasmtime_store_limiter(
  Handle store,
  int memory,
  int tableElements,
  int instances,
  int tables,
  int memories,
);
@Native<Void Function(Handle)>()
external void wasmtime_store_delete(Handle store);
@Native<Void Function(Handle, Uint64)>()
external void wasmtime_context_set_epoch_deadline(Handle context, int ticks);
@Native<Handle Function(Handle, Handle)>()
external Handle wasmtime_context_set_wasi(Handle context, Handle config);

@Native<Handle Function()>()
external Handle wasi_config_new();
@Native<Bool Function(Handle, Size, Pointer<Name>)>()
external bool wasi_config_set_argv(Handle config, int n, Pointer<Name> args);
@Native<Bool Function(Handle, Size, Pointer<Name>, Pointer<Name>)>()
external bool wasi_config_set_env(
  Handle config,
  int n,
  Pointer<Name> names,
  Pointer<Name> values,
);
@Native<Bool Function(Handle, Name, Name, Bool)>()
external bool wasi_config_preopen_dir(
  Handle config,
  Name path,
  Name guestPath,
  bool canChange,
);

@Native<Handle Function(Handle)>()
external Handle wasmtime_linker_new(Handle engine);
@Native<Void Function(Handle)>()
external void wasmtime_linker_delete(Handle linker);
@Native<Handle Function(Handle)>()
external Handle wasmtime_linker_define_wasi(Handle linker);
@Native<
  Handle Function(
    Handle,
    Name,
    Size,
    Name,
    Size,
    Handle,
    Pointer<NativeFunction<HostFunction>>,
    Handle,
    Handle,
  )
>()
external Handle wasmtime_linker_define_func_unchecked(
  Handle linker,
  Name module,
  int moduleSize,
  Name name,
  int nameSize,
  Handle type,
  Pointer<NativeFunction<HostFunction>> function,
  Handle data,
  Handle finalizer,
);
@Native<Handle Function(Handle, Handle, Handle, Pointer<Uint64>, Out)>()
external Handle wasmtime_linker_instantiate(
  Handle linker,
  Handle context,
  Handle module,
  Pointer<Uint64> instance,
  Out trap,
);
@Native<Bool Function(Handle, Pointer<Uint64>, Name, Size, Pointer<Extern>)>()
external bool wasmtime_instance_export_get(
  Handle context,
  Pointer<Uint64> instance,
  Name name,
  int nameSize,
  Pointer<Extern> out,
);

@Native<Handle Function(Uint8)>()
external Handle wasm_valtype_new(int kind);
@Native<Void Function(Pointer<ByteVec>, Size, Out)>()
external void wasm_valtype_vec_new(Pointer<ByteVec> out, int n, Out types);
@Native<Handle Function(Pointer<ByteVec>, Pointer<ByteVec>)>()
external Handle wasm_functype_new(
  Pointer<ByteVec> params,
  Pointer<ByteVec> results,
);
@Native<Void Function(Handle)>()
external void wasm_functype_delete(Handle type);
@Native<Void Function(Pointer<ByteVec>)>()
external void wasm_byte_vec_delete(Pointer<ByteVec> bytes);

@Native<Handle Function(Handle, Handle, Pointer<Int64>, Size, Out)>()
external Handle wasmtime_func_call_unchecked(
  Handle context,
  Handle function,
  Pointer<Int64> args,
  int n,
  Out trap,
);
@Native<Handle Function(Handle)>()
external Handle wasmtime_caller_context(Handle caller);
@Native<Bool Function(Handle, Name, Size, Pointer<Extern>)>()
external bool wasmtime_caller_export_get(
  Handle caller,
  Name name,
  int nameSize,
  Pointer<Extern> out,
);
@Native<Pointer<Uint8> Function(Handle, Handle)>()
external Pointer<Uint8> wasmtime_memory_data(Handle context, Handle memory);
@Native<Size Function(Handle, Handle)>()
external int wasmtime_memory_data_size(Handle context, Handle memory);

@Native<Void Function(Handle, Pointer<ByteVec>)>()
external void wasmtime_error_message(Handle error, Pointer<ByteVec> out);
@Native<Bool Function(Handle, Pointer<Int>)>()
external bool wasmtime_error_exit_status(Handle error, Pointer<Int> status);
@Native<Void Function(Handle)>()
external void wasmtime_error_delete(Handle error);
@Native<Handle Function(Name, Size)>()
external Handle wasmtime_trap_new(Name message, int size);
@Native<Bool Function(Handle, Pointer<Uint8>)>()
external bool wasmtime_trap_code(Handle trap, Pointer<Uint8> code);
@Native<Void Function(Handle, Pointer<ByteVec>)>()
external void wasm_trap_message(Handle trap, Pointer<ByteVec> out);
@Native<Void Function(Handle)>()
external void wasm_trap_delete(Handle trap);
