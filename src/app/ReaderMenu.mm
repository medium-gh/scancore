// The novel reader selects text across rich runs in Qt. Let UIKit place
// its menu over the selection without installing another text editor.
#import <UIKit/UIKit.h>

#include "App.h"

#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>

API_AVAILABLE(ios(16.0))
@interface ScReaderMenu : NSObject <UIEditMenuInteractionDelegate> {
@public
    QPointer<QObject> owner;
    QStringList labels;
    CGRect target;
}
@property(nonatomic, strong) UIEditMenuInteraction *interaction;
@end

@implementation ScReaderMenu
- (CGRect)editMenuInteraction:(UIEditMenuInteraction *)interaction
    targetRectForConfiguration:(UIEditMenuConfiguration *)configuration {
    return target;
}

- (UIMenu *)editMenuInteraction:(UIEditMenuInteraction *)interaction
           menuForConfiguration:(UIEditMenuConfiguration *)configuration
               suggestedActions:(NSArray<UIMenuElement *> *)suggested {
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
    __weak ScReaderMenu *weakSelf = self;
    for (int i = 0; i < labels.size(); ++i) {
        if (labels.at(i).isEmpty())
            continue;
        UIAction *action = [UIAction actionWithTitle:labels.at(i).toNSString() image:nil identifier:nil
            handler:^(UIAction *) {
                ScReaderMenu *menu = weakSelf;
                if (!menu || !menu->owner)
                    return;
                QPointer<QObject> reader = menu->owner;
                UIView *view = menu.interaction.view;
                const CGRect anchor = menu->target;
                const auto text = reader->property("menuText").toString();
                if (text.isEmpty())
                    return;
                if (i == 1 || i == 3) {
                    UIViewController *host = view.window.rootViewController;
                    while (host.presentedViewController)
                        host = host.presentedViewController;
                    if (!host)
                        return;
                    UIViewController *sheet;
                    if (i == 1) {
                        sheet = [[UIReferenceLibraryViewController alloc] initWithTerm:text.trimmed().toNSString()];
                    } else {
                        sheet = [[UIActivityViewController alloc] initWithActivityItems:@[text.toNSString()]
                                                                  applicationActivities:nil];
                        sheet.popoverPresentationController.sourceView = view;
                        sheet.popoverPresentationController.sourceRect = anchor;
                    }
                    [host presentViewController:sheet animated:YES completion:nil];
                }
                if (reader)
                    QMetaObject::invokeMethod(reader.data(), "readerAction", Q_ARG(QVariant, QVariant(i)));
            }];
        [items addObject:action];
    }
    return [UIMenu menuWithChildren:items];
}
@end

bool sc::App::readerMenu(QObject *owner, const QRectF &selection, const QStringList &labels) const {
    if (@available(iOS 16.0, *)) {
        static ScReaderMenu *current;
        if (current && (labels.size() || !current->owner || current->owner == owner)) {
            [current.interaction dismissMenu];
            [current.interaction.view removeInteraction:current.interaction];
            current = nil;
        }
        const auto item = qobject_cast<QQuickItem *>(owner);
        if (labels.isEmpty() || !item || !item->window() || !item->isVisible())
            return false;
        UIView *view = (__bridge UIView *)reinterpret_cast<void *>(item->window()->winId());
        if (!view.window)
            return false;
        const auto r = item->mapRectToScene(selection);
        const CGRect rect = CGRectIntersection(view.bounds, CGRectMake(r.x(), r.y(), r.width(), r.height()));
        if (CGRectIsEmpty(rect))
            return false;
        current = [ScReaderMenu new];
        current->owner = owner;
        current->target = rect;
        current->labels = labels;
        current.interaction = [[UIEditMenuInteraction alloc] initWithDelegate:current];
        [view addInteraction:current.interaction];
        const auto point = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
        [current.interaction presentEditMenuWithConfiguration:
            [UIEditMenuConfiguration configurationWithIdentifier:nil sourcePoint:point]];
        return true;
    }
    return false;
}
