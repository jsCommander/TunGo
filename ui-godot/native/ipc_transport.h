#ifndef TUNGO_IPC_TRANSPORT_H
#define TUNGO_IPC_TRANSPORT_H
#include <stdint.h>
#include <stddef.h>
typedef struct Ipc Ipc;
typedef struct {uint8_t kind,opcode,status; uint64_t id; size_t length; unsigned char *body;} IpcFrame;
Ipc *ipc_open(const char *endpoint);
int ipc_send(Ipc *, IpcFrame *);
int ipc_poll(Ipc *, IpcFrame *);
void ipc_destroy(Ipc *);
#endif
