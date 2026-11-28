// Tiny request/response IPC between the app and the background player (tempod):
// a UNIX socket carrying length-prefixed binary property lists.
#import <Foundation/Foundation.h>

#define TP_IPC_SOCKET_PATH "/var/tmp/com.ios4music.tempod.sock"

// Client: sends `request`, returns the reply or nil (daemon not running / timeout).
NSDictionary *TPIPCRequest(NSDictionary *request, NSTimeInterval timeout);

// Server: accepts connections on a background thread and runs `handler` on the MAIN thread
// for every request; the returned dictionary is sent back.
@protocol TPIPCHandler <NSObject>
- (NSDictionary *)handleCommand:(NSDictionary *)command;
@end

@interface TPIPCServer : NSObject {
    id<TPIPCHandler> handler;
    int listenFD;
}
- (id)initWithHandler:(id<TPIPCHandler>)h;
- (BOOL)start;
@end
