#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

// Returns a virtual base address such that (base + kRvaCfgBase) points to the
// standalone config buffer (0x5f15d8..0x5f1ab4). Used when libFluorite.dylib is absent.
uintptr_t iris_standalone_fake_base(void);

// Applies streamproof (disableUpdateMask) on Iris overlay layers in standalone mode.
void iris_standalone_set_streamproof(BOOL enabled);

// Starts standalone anti-ban + IL2CPP ESP/Aimbot/Misc loop (no-op if libFluorite.dylib is loaded).
void iris_standalone_start(BOOL isVerified, BOOL hasFlu);
void iris_standalone_set_verified(BOOL isVerified);
NSString *iris_standalone_status(void);
BOOL iris_reset_guest_account(void);

#ifdef __cplusplus
}
#endif
