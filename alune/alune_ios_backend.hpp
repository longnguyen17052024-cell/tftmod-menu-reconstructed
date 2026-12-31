// Native iOS backend for the Alune decision engine:
//   * in-process UE5 reflection bridge (runtime object/function/RPC discovery)
//   * in-app touch synthesis (UIKit UIEvent/UITouch) for menu/lobby button flow
//   * NSUserDefaults-backed Alune config
// No ADB, no emulator, no external process, no direct link to game symbols.

#pragma once
#import "alune_auto.hpp"
#import <Foundation/Foundation.h>

@interface AluneIOSBridge : NSObject
+ (AluneIOSBridge *)shared;
- (BOOL)sendTapAtLogicalX:(int)x720 y:(int)y720;
- (NSString *)probeSummary;
- (void)reprobe;
- (BOOL)ue5Ready;
- (BOOL)inGameDetected;
@end

namespace alune {

class IOSBackend : public Backend {
public:
    bool poll(Snapshot& out) override;
    bool tap(ButtonId button) override;
    bool tap_point(int x720, int y720) override;
    bool rpc(RpcId cmd, int arg0) override;
    double now() override;
    void log(const std::string& msg) override;
};

void load_config(Engine& engine);
void save_config(const Config& cfg);
Engine& auto_engine();              // singleton, config loaded on first use

// Last cached snapshot for UI readers (Brain tab); safe to call from ImGui.
Snapshot alune_last_snapshot();

} // namespace alune
