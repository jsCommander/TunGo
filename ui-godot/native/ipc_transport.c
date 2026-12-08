#include "ipc_transport.h"
#include <stdlib.h>
#include <string.h>
#if defined(_WIN32)
#include <windows.h>
typedef HANDLE Stream;
typedef CRITICAL_SECTION Mutex;
typedef HANDLE Thread;
#define BAD_STREAM INVALID_HANDLE_VALUE
static void lock(Mutex *m){EnterCriticalSection(m);}
static void unlock(Mutex *m){LeaveCriticalSection(m);}
static void nap(void){Sleep(5);}
#else
#include <pthread.h>
#include <unistd.h>
#include <errno.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
typedef int Stream;
typedef pthread_mutex_t Mutex;
typedef pthread_t Thread;
#define BAD_STREAM (-1)
static void lock(Mutex *m){pthread_mutex_lock(m);}
static void unlock(Mutex *m){pthread_mutex_unlock(m);}
static void nap(void){struct timespec t={0,5000000};nanosleep(&t,NULL);}
#endif
#define CAPACITY 32
#define MAX_BODY (4u<<20)
struct Ipc {
    Mutex mutex;
    Thread reader,writer;
    int writer_started,closing,opened,lost;
    Stream stream;
    char *endpoint;
    IpcFrame outgoing[CAPACITY],incoming[CAPACITY],latest;
    unsigned out_head,out_count,in_head,in_count;
};
static void free_frame(IpcFrame *f){free(f->body);memset(f,0,sizeof(*f));}
static int stopped(Ipc *p){lock(&p->mutex);int n=p->closing;unlock(&p->mutex);return n;}
static void lost(Ipc *p){lock(&p->mutex);p->closing=1;p->lost=1;unlock(&p->mutex);}
static int transfer(Ipc *p,void *buffer,size_t size,int writing){
    unsigned char *b=buffer;
    while(size && !stopped(p)){
#if defined(_WIN32)
        DWORD n=0;
        BOOL ok=writing?WriteFile(p->stream,b,(DWORD)size,&n,NULL):ReadFile(p->stream,b,(DWORD)size,&n,NULL);
        if(!ok||!n)return 0;
#else
#if defined(MSG_NOSIGNAL)
        ssize_t n=writing?send(p->stream,b,size,MSG_NOSIGNAL):recv(p->stream,b,size,0);
#else
        ssize_t n=writing?send(p->stream,b,size,0):recv(p->stream,b,size,0);
#endif
        if(n<0 && errno==EINTR)continue;
        if(n<=0)return 0;
#endif
        b+=n;size-=(size_t)n;
    }
    return size==0;
}
static void write_loop(Ipc *p){
    while(!stopped(p)){
        IpcFrame f={0};
        lock(&p->mutex);
        if(p->out_count){f=p->outgoing[p->out_head];memset(&p->outgoing[p->out_head],0,sizeof(f));p->out_head=(p->out_head+1)%CAPACITY;p->out_count--;}
        unlock(&p->mutex);
        if(!f.body){nap();continue;}
        unsigned char h[16]={0};
        for(unsigned i=0;i<4;i++)h[3-i]=(unsigned char)(f.length>>(i*8));
        h[4]=1;h[5]=f.opcode;
        for(unsigned i=0;i<8;i++)h[15-i]=(unsigned char)(f.id>>(i*8));
        int ok=transfer(p,h,16,1)&&transfer(p,f.body,f.length,1);
        free_frame(&f);
        if(!ok){lost(p);break;}
    }
}
#if defined(_WIN32)
static DWORD WINAPI writer_entry(void *arg){write_loop(arg);return 0;}
#else
static void *writer_entry(void *arg){write_loop(arg);return NULL;}
#endif
static void read_loop(Ipc *p){
#if defined(_WIN32)
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,p->endpoint,-1,NULL,0);
    wchar_t *path=calloc((size_t)n,sizeof(wchar_t));
    if(!path || !n){free(path);lost(p);return;}
    MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,p->endpoint,-1,path,n);
    Stream stream=CreateFileW(path,GENERIC_READ|GENERIC_WRITE,0,NULL,OPEN_EXISTING,0,NULL);free(path);
#else
    Stream stream=socket(AF_UNIX,SOCK_STREAM,0);
    if(stream!=BAD_STREAM){
        struct sockaddr_un address={0};address.sun_family=AF_UNIX;
        if(strlen(p->endpoint)>=sizeof(address.sun_path)){close(stream);lost(p);return;}
        memcpy(address.sun_path,p->endpoint,strlen(p->endpoint)+1);
#if defined(__APPLE__)
        int yes=1;setsockopt(stream,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));
#endif
        if(connect(stream,(struct sockaddr *)&address,sizeof(address))){close(stream);lost(p);return;}
        struct timeval timeout={5,0};setsockopt(stream,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
    }
#endif
    lock(&p->mutex);p->stream=stream;int closing=p->closing;if(stream!=BAD_STREAM&&!closing)p->opened=1;unlock(&p->mutex);
    if(stream==BAD_STREAM||closing){lost(p);return;}
#if defined(_WIN32)
    p->writer=CreateThread(NULL,0,writer_entry,p,0,NULL);p->writer_started=p->writer!=NULL;
#else
    p->writer_started=pthread_create(&p->writer,NULL,writer_entry,p)==0;
#endif
    if(!p->writer_started){lost(p);return;}
    while(!stopped(p)){
        unsigned char h[16];if(!transfer(p,h,16,0))break;
        size_t length=0;uint64_t id=0;
        for(unsigned i=0;i<4;i++)length=(length<<8)|h[i];
        for(unsigned i=8;i<16;i++)id=(id<<8)|h[i];
        if(!length||length>MAX_BODY||h[7]||h[4]<2||h[4]>3||h[6]>2||(h[4]==3&&(id||h[6]))||(h[4]==2&&(!id||id>INT64_MAX)))break;
        IpcFrame f={h[4],h[5],h[6],id,length,malloc(length)};
        if(!f.body||!transfer(p,f.body,length,0)){free_frame(&f);break;}
        lock(&p->mutex);
        if(f.kind==3){free_frame(&p->latest);p->latest=f;}
        else if(p->in_count<CAPACITY){p->incoming[(p->in_head+p->in_count)%CAPACITY]=f;p->in_count++;}
        else {free_frame(&f);p->closing=1;}
        unlock(&p->mutex);
    }
    lost(p);
}
#if defined(_WIN32)
static DWORD WINAPI reader_entry(void *arg){read_loop(arg);return 0;}
#else
static void *reader_entry(void *arg){read_loop(arg);return NULL;}
#endif
Ipc *ipc_open(const char *endpoint){
    Ipc *p=calloc(1,sizeof(*p));if(!p)return NULL;p->stream=BAD_STREAM;p->endpoint=strdup(endpoint);
    if(!p->endpoint){free(p);return NULL;}
#if defined(_WIN32)
    InitializeCriticalSection(&p->mutex);p->reader=CreateThread(NULL,0,reader_entry,p,0,NULL);
    if(!p->reader){DeleteCriticalSection(&p->mutex);free(p->endpoint);free(p);return NULL;}
#else
    pthread_mutex_init(&p->mutex,NULL);
    if(pthread_create(&p->reader,NULL,reader_entry,p)){pthread_mutex_destroy(&p->mutex);free(p->endpoint);free(p);return NULL;}
#endif
    return p;
}
int ipc_send(Ipc *p,IpcFrame *f){
    if(!p)return 0;
    lock(&p->mutex);
    int accepted=!p->closing && p->out_count<CAPACITY;
    if(accepted){p->outgoing[(p->out_head+p->out_count)%CAPACITY]=*f;p->out_count++;f->body=NULL;}
    unlock(&p->mutex);return accepted;
}
int ipc_poll(Ipc *p,IpcFrame *f){
    if(!p)return 0;
    int found=1;memset(f,0,sizeof(*f));lock(&p->mutex);
    if(p->opened){p->opened=0;f->opcode=1;}
    else if(p->in_count){*f=p->incoming[p->in_head];memset(&p->incoming[p->in_head],0,sizeof(*f));p->in_head=(p->in_head+1)%CAPACITY;p->in_count--;}
    else if(p->latest.body){*f=p->latest;memset(&p->latest,0,sizeof(*f));}
    else if(p->lost){p->lost=0;f->opcode=2;}
    else found=0;
    unlock(&p->mutex);return found;
}
void ipc_destroy(Ipc *p){
    if(!p)return;
    lock(&p->mutex);p->closing=1;Stream stream=p->stream;unlock(&p->mutex);
#if defined(_WIN32)
    CancelSynchronousIo(p->reader);
    if(stream!=BAD_STREAM)CancelIoEx(stream,NULL);
    WaitForSingleObject(p->reader,INFINITE);CloseHandle(p->reader);
    if(p->writer_started){CancelSynchronousIo(p->writer);WaitForSingleObject(p->writer,INFINITE);CloseHandle(p->writer);}
    if(p->stream!=BAD_STREAM)CloseHandle(p->stream);
    DeleteCriticalSection(&p->mutex);
#else
    if(stream!=BAD_STREAM)shutdown(stream,SHUT_RDWR);
    pthread_join(p->reader,NULL);
    if(p->writer_started){if(p->stream!=BAD_STREAM)shutdown(p->stream,SHUT_RDWR);pthread_join(p->writer,NULL);}
    if(p->stream!=BAD_STREAM)close(p->stream);
    pthread_mutex_destroy(&p->mutex);
#endif
    for(unsigned i=0;i<CAPACITY;i++){free_frame(&p->incoming[i]);free_frame(&p->outgoing[i]);}
    free_frame(&p->latest);free(p->endpoint);free(p);
}
