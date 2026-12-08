/* A small Godot C-ABI adapter, not a second application backend.
 * All Godot API calls happen during main-thread method calls, never from Go
 * goroutines. The 64-bit builtin storage sizes are verified by build_native.py.
 */
#if defined(__linux__)
#define _GNU_SOURCE
#endif
#include "gdextension_interface.h"
#include "tungo_abi.h"
#include <string.h>
#if defined(_WIN32)
#include <windows.h>
#else
#include <dlfcn.h>
#endif

_Static_assert(sizeof(void *) == 8, "TunGo's native bridge requires a 64-bit target");
typedef struct { uint64_t data[3]; } Value;
typedef struct { uint64_t data; } Name;
typedef struct { uint64_t handle; } Instance;

static GDExtensionClassLibraryPtr library;
static Name class_name;
static GDExtensionInterfaceVariantNewNil new_nil;
static GDExtensionInterfaceVariantDestroy destroy;
static GDExtensionInterfaceVariantGetType get_type;
static GDExtensionInterfaceVariantConstruct construct;
static GDExtensionInterfaceVariantSet set;
static GDExtensionInterfaceVariantCall call;
static GDExtensionInterfaceVariantNewCopy copy;
static GDExtensionInterfaceGetVariantFromTypeConstructor from_type;
static GDExtensionInterfaceGetVariantToTypeConstructor to_type;
static GDExtensionInterfaceVariantGetPtrDestructor destructor;
static GDExtensionInterfaceStringNewWithUtf8Chars new_string;
static GDExtensionInterfaceStringToUtf8Chars string_utf8;
static GDExtensionInterfaceStringNameNewWithUtf8Chars new_name;
static GDExtensionInterfaceClassdbConstructObject2 construct_object;
static GDExtensionInterfaceObjectSetInstance set_instance;
static GDExtensionInterfaceClassdbRegisterExtensionClass4 register_class;
static GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
static GDExtensionInterfaceClassdbGetMethodBind get_method_bind;
static GDExtensionInterfaceObjectMethodBindPtrcall object_ptrcall;
static GDExtensionMethodBindPtr notification;

/* Go's shared runtime cannot be hot-unloaded. Keep the core module loaded until
 * process exit even when Godot closes the GDExtension module during teardown. */
static int pin_core_runtime(void) {
#if defined(TUNGO_IPC)
    return 1;
#elif defined(_WIN32)
    HMODULE module;
    return GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
            (LPCSTR)(uintptr_t)TungoOpen, &module) != 0;
#else
    Dl_info info;
    if (!dladdr((void *)(uintptr_t)TungoOpen, &info)) return 0;
    return dlopen(info.dli_fname, RTLD_NOW | RTLD_NODELETE) != NULL;
#endif
}

static Value text(const char *s) {
    Name str;
    Value v;
    new_string(&str, s ? s : "");
    from_type(GDEXTENSION_VARIANT_TYPE_STRING)(&v, &str);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING)(&str);
    return v;
}
static Value integer(int64_t n) { Value v; from_type(GDEXTENSION_VARIANT_TYPE_INT)(&v, &n); return v; }
static Value real(double n) { Value v; from_type(GDEXTENSION_VARIANT_TYPE_FLOAT)(&v, &n); return v; }
static Value boolean_value(GDExtensionBool b) { Value v; from_type(GDEXTENSION_VARIANT_TYPE_BOOL)(&v, &b); return v; }
static Value container(GDExtensionVariantType type) {
    Value v;
    GDExtensionCallError error;
    construct(type, &v, NULL, 0, &error);
    return v;
}
/* put/push take ownership of the temporary value. Godot retains its own copy. */
static void put(Value *dict, const char *key, Value v) {
    Value k = text(key);
    GDExtensionBool valid;
    set(dict, &k, &v, &valid);
    destroy(&k); destroy(&v);
}
static void push(Value *array, Value v) {
    Name method;
    new_name(&method, "append");
    GDExtensionConstVariantPtr args[] = { &v };
    Value result;
    GDExtensionCallError error;
    call(array, &method, args, 1, &result, &error);
    destroy(&result); destroy(&v);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&method);
}
#ifndef TUNGO_IPC
static Value error_value(TungoError *e) {
    if (!e) { Value nil; new_nil(&nil); return nil; }
    Value v = container(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
    put(&v, "code", text(e->code)); put(&v, "message", text(e->message));
    return v;
}
static Value view_value(TungoView *v) {
    Value out = container(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
    put(&out, "version", text(v->version));
    Value profiles = container(GDEXTENSION_VARIANT_TYPE_ARRAY);
    for (int64_t i = 0; i < v->profile_count; ++i) {
        TungoProfile *p = &v->profiles[i];
        Value profile = container(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
        put(&profile, "id", text(p->id)); put(&profile, "name", text(p->name));
        put(&profile, "endpoint", text(p->endpoint)); put(&profile, "transport", text(p->transport));
        push(&profiles, profile);
    }
    put(&out, "profiles", profiles);
    Value logs = container(GDEXTENSION_VARIANT_TYPE_ARRAY);
    for (int64_t i = 0; i < v->log_count; ++i) {
        TungoLog *e = &v->logs[i];
        Value entry = container(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
        put(&entry, "time", text(e->time)); put(&entry, "level", text(e->level)); put(&entry, "message", text(e->message));
        push(&logs, entry);
    }
    put(&out, "logs", logs);
    TungoSnapshot *s = &v->snapshot;
    Value snapshot = container(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
    put(&snapshot, "state", text(s->state)); put(&snapshot, "session_id", text(s->session_id));
    put(&snapshot, "active_profile_id", text(s->profile_id)); put(&snapshot, "last_error", error_value(s->failure));
    Value addresses = container(GDEXTENSION_VARIANT_TYPE_ARRAY);
    for (int64_t i = 0; i < s->address_count; ++i) push(&addresses, text(s->addresses[i]));
    put(&snapshot, "tunnel_addresses", addresses);
    Value stats = container(GDEXTENSION_VARIANT_TYPE_DICTIONARY);
    put(&stats, "rx_bytes", integer(s->stats.rx_bytes)); put(&stats, "tx_bytes", integer(s->stats.tx_bytes));
    put(&stats, "rx_bytes_per_second", integer(s->stats.rx_rate)); put(&stats, "tx_bytes_per_second", integer(s->stats.tx_rate));
    put(&stats, "elapsed_seconds", real(s->stats.elapsed)); put(&snapshot, "stats", stats);
    put(&out, "snapshot", snapshot);
    return out;
}
#endif
static TungoInput argument_string(GDExtensionConstVariantPtr v) {
    Name str;
    to_type(GDEXTENSION_VARIANT_TYPE_STRING)(&str, (GDExtensionVariantPtr)v);
    int64_t size = string_utf8(&str, NULL, 0);
    char *out = calloc(size + 1, 1);
    string_utf8(&str, out, size);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING)(&str);
    return (TungoInput){out, size};
}
static int64_t argument_int(GDExtensionConstVariantPtr v) {
    int64_t out; to_type(GDEXTENSION_VARIANT_TYPE_INT)(&out, (GDExtensionVariantPtr)v); return out;
}
#ifndef TUNGO_IPC
static GDExtensionBool argument_bool(GDExtensionConstVariantPtr v) {
    GDExtensionBool out; to_type(GDEXTENSION_VARIANT_TYPE_BOOL)(&out, (GDExtensionVariantPtr)v); return out;
}
#endif

#ifdef TUNGO_IPC
#include "ipc_godot.inc"
#else
typedef enum { API_VERSION, OPEN, POLL, IMPORT, IMPORT_FILE, DELETE, CONNECT, DISCONNECT, CLEAR_LOGS, SHUTDOWN } Operation;
typedef struct {
    const char *name;
    Operation op;
    int count;
    GDExtensionVariantType args[3], result;
} Method;
#define STR GDEXTENSION_VARIANT_TYPE_STRING
#define INT GDEXTENSION_VARIANT_TYPE_INT
#define BOOL GDEXTENSION_VARIANT_TYPE_BOOL
#define DICT GDEXTENSION_VARIANT_TYPE_DICTIONARY
static Method methods[] = {
    { "api_version", API_VERSION, 0, {0}, INT },
    { "open", OPEN, 3, {STR, STR, BOOL}, BOOL },
    { "poll", POLL, 0, {0}, DICT },
    { "import_profile", IMPORT, 3, {INT, STR, STR}, BOOL },
    { "import_file", IMPORT_FILE, 3, {INT, STR, STR}, BOOL },
    { "delete_profile", DELETE, 2, {INT, STR}, BOOL },
    { "connect_profile", CONNECT, 2, {INT, STR}, BOOL },
    { "disconnect", DISCONNECT, 1, {INT}, BOOL },
    { "clear_logs", CLEAR_LOGS, 1, {INT}, BOOL },
    { "shutdown", SHUTDOWN, 0, {0}, BOOL },
};

static void method_call(void *userdata, GDExtensionClassInstancePtr instance,
        const GDExtensionConstVariantPtr *args, GDExtensionInt count,
        GDExtensionVariantPtr ret, GDExtensionCallError *error) {
    Method *m = userdata;
    Instance *self = instance;
    error->error = GDEXTENSION_CALL_OK;
    if (count != m->count) {
        error->error = count < m->count ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = m->count; new_nil(ret); return;
    }
    for (int i = 0; i < m->count; ++i) {
        if (get_type(args[i]) != m->args[i]) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->argument = i; error->expected = m->args[i]; new_nil(ret); return;
        }
    }
    Value result;
    if (m->op == API_VERSION) {
        result = integer(TUNGO_API_VERSION);
    } else if (m->op == OPEN) {
        if (self->handle) { result = boolean_value(0); }
        else {
            TungoInput worker = argument_string(args[0]), fixture = argument_string(args[1]);
            self->handle = TungoOpen(worker, fixture, argument_bool(args[2]));
            free(worker.data); free(fixture.data); result = boolean_value(self->handle != 0);
        }
    } else if (m->op == POLL) {
        result = container(DICT);
        TungoEvent *e = TungoPoll(self->handle);
        if (e) {
            put(&result, "id", integer(e->request_id));
            put(&result, "completed", boolean_value(e->completed)); put(&result, "closed", boolean_value(e->closed));
            if (e->failure) put(&result, "error", error_value(e->failure));
            if (e->view) put(&result, "view", view_value(e->view));
            tungo_event_free(e);
        }
    } else if (m->op == SHUTDOWN) {
        TungoShutdown(self->handle); result = boolean_value(1);
    } else {
        int64_t id = argument_int(args[0]);
        TungoInput a = m->count > 1 ? argument_string(args[1]) : (TungoInput){0};
        TungoInput b = m->count > 2 ? argument_string(args[2]) : (TungoInput){0};
        int accepted = 0;
        switch (m->op) {
            case IMPORT: accepted = TungoImport(self->handle, id, a, b); break;
            case IMPORT_FILE: accepted = TungoImportFile(self->handle, id, a, b); break;
            case DELETE: accepted = TungoDelete(self->handle, id, a); break;
            case CONNECT: accepted = TungoConnect(self->handle, id, a); break;
            case DISCONNECT: accepted = TungoDisconnect(self->handle, id); break;
            case CLEAR_LOGS: accepted = TungoClearLogs(self->handle, id); break;
            default: break;
        }
        free(a.data); free(b.data); result = boolean_value(accepted);
    }
    copy(ret, &result); destroy(&result);
}
#endif

static void method_ptrcall(void *userdata, GDExtensionClassInstancePtr instance,
        const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
    Method *m = userdata;
    Value values[3], result;
    GDExtensionConstVariantPtr pointers[3];
    for (int i = 0; i < m->count; ++i) { from_type(m->args[i])(&values[i], (GDExtensionTypePtr)args[i]); pointers[i] = &values[i]; }
    GDExtensionCallError error;
    method_call(userdata, instance, pointers, m->count, &result, &error);
    to_type(m->result)(ret, &result);
    destroy(&result);
    for (int i = 0; i < m->count; ++i) destroy(&values[i]);
}

static GDExtensionObjectPtr create_instance(void *userdata, GDExtensionBool notify_postinitialize) {
    (void)userdata;
    Name parent;
    new_name(&parent, "RefCounted");
    GDExtensionObjectPtr object = construct_object(&parent);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&parent);
    set_instance(object, &class_name, calloc(1, sizeof(Instance)));
    if (notify_postinitialize) {
        int64_t what = 0; /* Object.NOTIFICATION_POSTINITIALIZE */
        GDExtensionBool reversed = 0;
        GDExtensionConstTypePtr args[] = { &what, &reversed };
        object_ptrcall(notification, object, args, NULL);
    }
    return object;
}
static void free_instance(void *userdata, GDExtensionClassInstancePtr instance) {
    (void)userdata;
    Instance *self = instance;
#ifdef TUNGO_IPC
    ipc_destroy((Ipc *)(uintptr_t)self->handle);
#else
    TungoRelease(self->handle);
#endif
    free(self);
}
static void initialize(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    Name parent, empty;
#ifdef TUNGO_IPC
    new_name(&class_name, "TunGoIpc");
#else
    new_name(&class_name, "TunGoNative");
#endif
    new_name(&parent, "RefCounted"); new_name(&empty, "");
    Name empty_string; new_string(&empty_string, "");
    Name object_name, notification_name;
    new_name(&object_name, "Object"); new_name(&notification_name, "notification");
    notification = get_method_bind(&object_name, &notification_name, 4023243586);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&object_name);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&notification_name);
    GDExtensionClassCreationInfo4 info = {0};
    info.is_exposed = 1; info.create_instance_func = create_instance; info.free_instance_func = free_instance;
    register_class(library, &class_name, &parent, &info);
    for (unsigned i = 0; i < sizeof(methods) / sizeof(Method); ++i) {
        Method *m = &methods[i];
        Name name; new_name(&name, m->name);
        GDExtensionPropertyInfo args[3] = {0}, result = {0};
        Name arg_names[3];
        GDExtensionClassMethodArgumentMetadata metadata[3] = {0};
        const char *labels[3] = { "request_id", "profile_id", "content" };
#ifdef TUNGO_IPC
        if (m->op == OPEN) labels[0] = "endpoint";
        if (m->op == SEND) {labels[1] = "opcode";labels[2] = "body";}
#else
        if (m->op == OPEN) { labels[0] = "worker_executable"; labels[1] = "fixture_root"; labels[2] = "test_profile"; }
        if (m->op == IMPORT || m->op == IMPORT_FILE) labels[1] = "profile_name";
        if (m->op == IMPORT_FILE) labels[2] = "path";
#endif
        for (int j = 0; j < m->count; ++j) {
            new_name(&arg_names[j], labels[j]);
            args[j].type = m->args[j]; args[j].name = &arg_names[j]; args[j].class_name = &empty; args[j].hint_string = &empty_string;
        }
        result.type = m->result; result.name = &empty; result.class_name = &empty; result.hint_string = &empty_string;
        GDExtensionClassMethodInfo method = {0};
        method.name = &name; method.method_userdata = m; method.call_func = method_call; method.ptrcall_func = method_ptrcall;
        method.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL; method.has_return_value = 1; method.return_value_info = &result;
        method.argument_count = m->count; method.arguments_info = args; method.arguments_metadata = metadata;
        register_method(library, &class_name, &method);
        for (int j = 0; j < m->count; ++j) destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&arg_names[j]);
        destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&name);
    }
    destructor(GDEXTENSION_VARIANT_TYPE_STRING)(&empty_string);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&empty);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&parent);
}
static void deinitialize(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
#ifndef TUNGO_IPC
    TungoFinalize();
#endif
    unregister_class(library, &class_name);
    destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&class_name);
}

#if defined(_WIN32)
#define EXPORT __declspec(dllexport)
#else
#define EXPORT __attribute__((visibility("default")))
#endif
EXPORT GDExtensionBool tungo_library_init(GDExtensionInterfaceGetProcAddress get,
        GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *init) {
    if (!pin_core_runtime()) return 0;
    library = p_library;
#define LOAD(variable, type, name) do { \
    GDExtensionInterfaceFunctionPtr address = get(name); \
    if (!address) return 0; \
    _Static_assert(sizeof(type) == sizeof(address), "Incompatible Godot function pointer ABI"); \
    memcpy(&variable, &address, sizeof(variable)); \
} while (0)
    LOAD(new_nil, GDExtensionInterfaceVariantNewNil, "variant_new_nil");
    LOAD(destroy, GDExtensionInterfaceVariantDestroy, "variant_destroy");
    LOAD(copy, GDExtensionInterfaceVariantNewCopy, "variant_new_copy");
    LOAD(get_type, GDExtensionInterfaceVariantGetType, "variant_get_type");
    LOAD(construct, GDExtensionInterfaceVariantConstruct, "variant_construct");
    LOAD(set, GDExtensionInterfaceVariantSet, "variant_set");
    LOAD(call, GDExtensionInterfaceVariantCall, "variant_call");
    LOAD(from_type, GDExtensionInterfaceGetVariantFromTypeConstructor, "get_variant_from_type_constructor");
    LOAD(to_type, GDExtensionInterfaceGetVariantToTypeConstructor, "get_variant_to_type_constructor");
    LOAD(destructor, GDExtensionInterfaceVariantGetPtrDestructor, "variant_get_ptr_destructor");
    LOAD(new_string, GDExtensionInterfaceStringNewWithUtf8Chars, "string_new_with_utf8_chars");
    LOAD(string_utf8, GDExtensionInterfaceStringToUtf8Chars, "string_to_utf8_chars");
    LOAD(new_name, GDExtensionInterfaceStringNameNewWithUtf8Chars, "string_name_new_with_utf8_chars");
    LOAD(construct_object, GDExtensionInterfaceClassdbConstructObject2, "classdb_construct_object2");
    LOAD(set_instance, GDExtensionInterfaceObjectSetInstance, "object_set_instance");
    LOAD(register_class, GDExtensionInterfaceClassdbRegisterExtensionClass4, "classdb_register_extension_class4");
    LOAD(unregister_class, GDExtensionInterfaceClassdbUnregisterExtensionClass, "classdb_unregister_extension_class");
    LOAD(register_method, GDExtensionInterfaceClassdbRegisterExtensionClassMethod, "classdb_register_extension_class_method");
    LOAD(get_method_bind, GDExtensionInterfaceClassdbGetMethodBind, "classdb_get_method_bind");
    LOAD(object_ptrcall, GDExtensionInterfaceObjectMethodBindPtrcall, "object_method_bind_ptrcall");
#undef LOAD
    init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    init->initialize = initialize; init->deinitialize = deinitialize; init->userdata = NULL;
    return 1;
}
