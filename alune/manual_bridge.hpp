// Command bridge for manual/assist actions reconstructed from tftmod.dylib.
#pragma once
#import <Foundation/Foundation.h>
#include <string>

namespace alune {
struct ManualBridge {
    static std::string& last_cmd() { static std::string s("(none)"); return s; }
    static std::string& last_result() { static std::string s("ready"); return s; }
    static void post(const char* cmd) {
        if (!cmd) return;
        last_cmd() = cmd;
        last_result() = std::string("posted: ") + cmd;
        @autoreleasepool {
            NSString *c = [NSString stringWithUTF8String:cmd];
            NSDictionary *u = @{ @"cmd": c ?: @"" };
            [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModManualRequest" object:nil userInfo:u];
            [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTMod.manualReq" object:nil userInfo:u];
        }
    }
};
} // namespace alune
