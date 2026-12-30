// Undocumented AppKit calls, confirmed present on macOS 27.2.1 by runtime probing.
#import <AppKit/AppKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface NSTouchBar (EmberPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)bar
                         placement:(long long)placement
          systemTrayItemIdentifier:(nullable NSTouchBarItemIdentifier)identifier;
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)bar;
@end
@interface NSTouchBarItem (EmberPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item;
@end
NS_ASSUME_NONNULL_END
