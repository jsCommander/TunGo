#include "ipc_transport.h"
#include "vendor/cmp/cmp.h"
#include <limits.h>

typedef enum {API_VERSION,OPEN,POLL,SEND,CLOSE_TRANSPORT} Operation;
typedef struct {const char *name;Operation op;int count;GDExtensionVariantType args[3],result;} Method;
#define STR GDEXTENSION_VARIANT_TYPE_STRING
#define INT GDEXTENSION_VARIANT_TYPE_INT
#define BOOL GDEXTENSION_VARIANT_TYPE_BOOL
#define DICT GDEXTENSION_VARIANT_TYPE_DICTIONARY
static Method methods[]={
    {"api_version",API_VERSION,0,{0},INT},{"open",OPEN,1,{STR},BOOL},
    {"poll",POLL,0,{0},DICT},{"send_request",SEND,3,{INT,INT,DICT},BOOL},
    {"close_transport",CLOSE_TRANSPORT,0,{0},BOOL}
};
typedef struct {unsigned char *data;size_t size,position;int valid;} Buffer;
static bool memory_read(cmp_ctx_t *ctx,void *out,size_t count){Buffer *b=ctx->buf;if(count>b->size-b->position)return false;memcpy(out,b->data+b->position,count);b->position+=count;return true;}
static size_t memory_write(cmp_ctx_t *ctx,const void *data,size_t count){
    Buffer *b=ctx->buf;if(count>(4u<<20)-b->size)return 0;
    unsigned char *p=realloc(b->data,b->size+count);if(!p)return 0;
    b->data=p;memcpy(p+b->size,data,count);b->size+=count;return count;
}
static Value nil_value(void){Value v;new_nil(&v);return v;}
static Value decode_value(cmp_ctx_t *ctx,unsigned depth){
    Buffer *b=ctx->buf;cmp_object_t object;
    if(depth>16||!cmp_read_object(ctx,&object)){b->valid=0;return nil_value();}
    switch(object.type){
    case CMP_TYPE_NIL:return nil_value();
    case CMP_TYPE_BOOLEAN:return boolean_value(object.as.boolean);
    case CMP_TYPE_POSITIVE_FIXNUM:case CMP_TYPE_UINT8:return integer(object.as.u8);
    case CMP_TYPE_UINT16:return integer(object.as.u16);
    case CMP_TYPE_UINT32:return integer(object.as.u32);
    case CMP_TYPE_UINT64:if(object.as.u64>INT64_MAX){b->valid=0;return nil_value();}return integer((int64_t)object.as.u64);
    case CMP_TYPE_NEGATIVE_FIXNUM:case CMP_TYPE_SINT8:return integer(object.as.s8);
    case CMP_TYPE_SINT16:return integer(object.as.s16);
    case CMP_TYPE_SINT32:return integer(object.as.s32);
    case CMP_TYPE_SINT64:return integer(object.as.s64);
    case CMP_TYPE_FLOAT:return real(object.as.flt);
    case CMP_TYPE_DOUBLE:return real(object.as.dbl);
    case CMP_TYPE_FIXSTR:case CMP_TYPE_STR8:case CMP_TYPE_STR16:case CMP_TYPE_STR32:{
        uint32_t n=object.as.str_size;if(n>b->size-b->position){b->valid=0;return nil_value();}
        char *str=calloc((size_t)n+1,1);if(!str){b->valid=0;return nil_value();}
        memory_read(ctx,str,n);Value v=text(str);free(str);return v;
    }
    case CMP_TYPE_FIXARRAY:case CMP_TYPE_ARRAY16:case CMP_TYPE_ARRAY32:{
        uint32_t n=object.as.array_size;if(n>32768||n>b->size-b->position){b->valid=0;return nil_value();}
        Value v=container(GDEXTENSION_VARIANT_TYPE_ARRAY);for(uint32_t i=0;i<n&&b->valid;i++)push(&v,decode_value(ctx,depth+1));return v;
    }
    case CMP_TYPE_FIXMAP:case CMP_TYPE_MAP16:case CMP_TYPE_MAP32:{
        uint32_t n=object.as.map_size;if(n>32768||n>(b->size-b->position)/2){b->valid=0;return nil_value();}
        Value v=container(DICT);
        for(uint32_t i=0;i<n&&b->valid;i++){
            Value key=decode_value(ctx,depth+1),value=decode_value(ctx,depth+1);
            if(get_type(&key)!=STR)b->valid=0;
            else {GDExtensionBool valid;set(&v,&key,&value,&valid);if(!valid)b->valid=0;}
            destroy(&key);destroy(&value);
        }return v;
    }
    default:b->valid=0;return nil_value();
    }
}
static Value invoke(Value *v,const char *label,const Value *argument){
    Name name;new_name(&name,label);Value out;GDExtensionCallError error;
    GDExtensionConstVariantPtr args[]={argument};call(v,&name,args,argument?1:0,&out,&error);destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&name);return out;
}
static bool encode_value(cmp_ctx_t *ctx,GDExtensionConstVariantPtr value,unsigned depth){
    if(depth>16)return false;
    switch(get_type(value)){
    case GDEXTENSION_VARIANT_TYPE_NIL:return cmp_write_nil(ctx);
    case BOOL:{GDExtensionBool v;to_type(BOOL)(&v,(GDExtensionVariantPtr)value);return cmp_write_bool(ctx,v);}
    case INT:return cmp_write_integer(ctx,argument_int(value));
    case GDEXTENSION_VARIANT_TYPE_FLOAT:{double v;to_type(GDEXTENSION_VARIANT_TYPE_FLOAT)(&v,(GDExtensionVariantPtr)value);return cmp_write_decimal(ctx,v);}
    case STR:{TungoInput s=argument_string(value);bool ok=s.size<=(4<<20)&&cmp_write_str(ctx,s.data,(uint32_t)s.size);free(s.data);return ok;}
    case GDEXTENSION_VARIANT_TYPE_ARRAY:{
        Value size=invoke((Value *)value,"size",NULL);int64_t n=argument_int(&size);destroy(&size);
        bool ok=n>=0&&n<=32768&&cmp_write_array(ctx,(uint32_t)n);
        for(int64_t i=0;i<n&&ok;i++){
            Value index=integer(i),element=invoke((Value *)value,"get",&index);
            ok=encode_value(ctx,&element,depth+1);destroy(&index);destroy(&element);
        }return ok;
    }
    case DICT:{
        Value keys=invoke((Value *)value,"keys",NULL),size=invoke(&keys,"size",NULL);int64_t n=argument_int(&size);destroy(&size);
        bool ok=n<=32768&&cmp_write_map(ctx,(uint32_t)n);
        for(int64_t i=0;i<n&&ok;i++){
            Value index=integer(i),key=invoke(&keys,"get",&index),v=invoke((Value *)value,"get",&key);
            ok=get_type(&key)==STR&&encode_value(ctx,&key,depth+1)&&encode_value(ctx,&v,depth+1);
            destroy(&index);destroy(&key);destroy(&v);
        }destroy(&keys);return ok;
    }
    default:return false;
    }
}
static void method_call(void *userdata,GDExtensionClassInstancePtr instance,
        const GDExtensionConstVariantPtr *args,GDExtensionInt count,GDExtensionVariantPtr ret,GDExtensionCallError *error){
    Method *m=userdata;Instance *self=instance;error->error=GDEXTENSION_CALL_OK;
    if(count!=m->count){error->error=GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;new_nil(ret);return;}
    for(int i=0;i<m->count;i++)if(get_type(args[i])!=m->args[i]){error->error=GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;error->argument=i;error->expected=m->args[i];new_nil(ret);return;}
    Ipc *p=(Ipc *)(uintptr_t)self->handle;Value result;
    switch(m->op){
    case API_VERSION:result=integer(1);break;
    case OPEN:{TungoInput endpoint=argument_string(args[0]);if(!p)self->handle=(uintptr_t)ipc_open(endpoint.data);free(endpoint.data);result=boolean_value(!p&&self->handle!=0);break;}
    case CLOSE_TRANSPORT:ipc_destroy(p);self->handle=0;result=boolean_value(1);break;
    case SEND:{
        Buffer buffer={0};cmp_ctx_t ctx;cmp_init(&ctx,&buffer,NULL,NULL,memory_write);
        int64_t id=argument_int(args[0]),opcode=argument_int(args[1]);
        int ok=id>0&&opcode>=0&&opcode<128&&encode_value(&ctx,args[2],0);
        IpcFrame f={1,(uint8_t)opcode,0,(uint64_t)id,buffer.size,buffer.data};
        ok=ok&&ipc_send(p,&f);free(f.body);result=boolean_value(ok);break;
    }
    case POLL:{
        result=container(DICT);IpcFrame f;
        if(ipc_poll(p,&f)){
            put(&result,"kind",integer(f.kind));put(&result,"opcode",integer(f.opcode));put(&result,"status",integer(f.status));put(&result,"id",integer((int64_t)f.id));
            if(f.body){Buffer b={f.body,f.length,0,1};cmp_ctx_t ctx;cmp_init(&ctx,&b,memory_read,NULL,NULL);Value body=decode_value(&ctx,0);
                if(b.valid&&b.position==b.size&&get_type(&body)==DICT)put(&result,"body",body);
                else {destroy(&body);destroy(&result);result=container(DICT);put(&result,"kind",integer(0));put(&result,"opcode",integer(2));ipc_destroy(p);self->handle=0;}
                free(f.body);
            }
        }break;
    }
    default:result=boolean_value(0);break;
    }
    copy(ret,&result);destroy(&result);
}
