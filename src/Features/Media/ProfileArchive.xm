#import <UIKit/UIKit.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <objc/runtime.h>
@interface NSObject (SCIInstagramArchive)
- (id)currentUserPK;
- (id)toUserDict;
- (instancetype)initWithURL:(NSURL *)url module:(id)module;
- (NSUInteger)HTTPMethod;
- (instancetype)initWithURL:(NSURL *)url HTTPMethod:(NSUInteger)method module:(id)module forceIGAPIHeaders:(BOOL)force;
- (id)startRequest:(id)request policy:(id)policy completionQueue:(dispatch_queue_t)queue
      cacheHandler:(id)cache successHandler:(void (^)(id))success failureHandler:(void (^)(id))failure;
@end

static char SCINetworkKey, SCIPolicyKey;
@interface SCINetworkRef : NSObject
@property(nonatomic,weak) id network;
@end
@implementation SCINetworkRef
@end

static void SCIObservePolicy(id network, id policy) {
    if (!policy || objc_getAssociatedObject(network,&SCIPolicyKey)) return;
    if ([policy isKindOfClass:NSClassFromString(@"IGRequestPolicy")] &&
        [policy respondsToSelector:@selector(copyWithZone:)])
        objc_setAssociatedObject(network,&SCIPolicyKey,policy,OBJC_ASSOCIATION_COPY);
}

static id SCIField(id object, NSString *field) {
    @try { return [object valueForKey:field]; }
    @catch (NSException *exception) { return nil; }
}

static NSString *SCIIdentifier(id value) {
    if (![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) return nil;
    NSString *number = [value description];
    return [number rangeOfString:@"^[0-9]{1,24}$" options:NSRegularExpressionSearch].location == NSNotFound ? nil : number;
}
static NSString *const SCIFolderKey = @"SCInsta.ProfileArchive.folder";
static const char *SCIEngine =
#include "ProfileArchiveJS.hpp"
;

static BOOL SCIValidName(NSString *name) {
    return [name isKindOfClass:NSString.class] && name.length &&
        [name rangeOfString:@"^[A-Za-z0-9_][A-Za-z0-9_.]{0,29}$|^\\.[A-Za-z0-9_][A-Za-z0-9_.]{0,27}$"
                    options:NSRegularExpressionSearch].location != NSNotFound;
}

static BOOL SCIMediaURL(NSURL *url) {
    NSString *host = url.host.lowercaseString;
    return [url.scheme isEqual:@"https"] && !url.port && !url.user && !url.password &&
        ([host hasSuffix:@".cdninstagram.com"] || [host hasSuffix:@".fbcdn.net"] ||
         [host hasSuffix:@".instagram.com"]);
}

@interface SCIProfileArchive : UIViewController <UIDocumentPickerDelegate, NSURLSessionTaskDelegate>
@property(nonatomic,copy) NSString *name, *issue;
@property(nonatomic,strong) NSURL *folder;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,strong) JSContext *context;
@property(nonatomic,strong) JSValue *iterator;
@property(nonatomic,strong) id pending;
@property(nonatomic,weak) id network;
@property(nonatomic,copy) NSString *profileID, *accountID;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic) NSInteger saved, skipped, failed, run;
@property(nonatomic) BOOL started;
@end

@implementation SCIProfileArchive
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [@"@" stringByAppendingString:self.name];
    self.modalInPresentation = YES;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Chiudi"
        style:UIBarButtonItemStylePlain target:self action:@selector(closeArchive)];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.status = [UILabel new];
    self.status.numberOfLines = 0;
    self.status.textAlignment = NSTextAlignmentCenter;
    self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.spinner,self.status]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.status.heightAnchor constraintGreaterThanOrEqualToConstant:65]
    ]];
}

- (BOOL)useFolder:(NSURL *)url {
    if (![url startAccessingSecurityScopedResource]) return NO;
    NSURL *root = [[url URLByAppendingPathComponent:@"SCInsta"] URLByAppendingPathComponent:self.name];
    if (![NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:NULL]) {
        [url stopAccessingSecurityScopedResource];
        return NO;
    }
    self.folder = url;
    NSData *bookmark = [url bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
        includingResourceValuesForKeys:nil relativeToURL:nil error:NULL];
    if (bookmark) [NSUserDefaults.standardUserDefaults setObject:bookmark forKey:SCIFolderKey];
    [self loadProfile];
    return YES;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.started) return;
    self.started = YES;
    NSData *data = [NSUserDefaults.standardUserDefaults dataForKey:SCIFolderKey];
    if (data && [self useFolder:[NSURL URLByResolvingBookmarkData:data options:(NSURLBookmarkResolutionOptions)0 relativeToURL:nil
        bookmarkDataIsStale:NULL error:NULL]]) return;
    [self chooseFolder];
}

- (void)chooseFolder {
    self.status.text = @"Scegli una cartella in File per gli archivi SCInsta.";
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initWithDocumentTypes:@[@"public.folder"] inMode:UIDocumentPickerModeOpen];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (![self useFolder:urls.firstObject]) {
        self.status.text = @"Cartella non scrivibile.";
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Scegli"
            style:UIBarButtonItemStylePlain target:self action:@selector(chooseFolder)];
    }
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self closeArchive];
}

- (void)stop {
    self.run++;
    if ([self.pending respondsToSelector:@selector(cancel)]) [(NSOperation *)self.pending cancel];
    self.pending = nil;
    self.iterator = nil;
    self.context = nil;
    [self.session invalidateAndCancel];
    self.session = nil;

}
- (void)closeArchive {
    [self stop];
    [self.folder stopAccessingSecurityScopedResource];
    self.folder = nil;
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)showStatus:(NSString *)message {
    self.status.text = [NSString stringWithFormat:@"%@\nSalvati %ld  •  Già presenti %ld  •  Errori %ld\nFile → %@/SCInsta/%@",
        message,(long)self.saved,(long)self.skipped,(long)self.failed,self.folder.lastPathComponent,self.name];
}
- (void)finish:(NSString *)message {
    [self stop];
    [self showStatus:message];
    UIBarButtonItem *retry = [[UIBarButtonItem alloc] initWithTitle:@"Riprova"
        style:UIBarButtonItemStylePlain target:self action:@selector(loadProfile)];
    self.navigationItem.rightBarButtonItem = retry;
    [self.spinner stopAnimating];
}

- (void)loadProfile {
    [self stop];
    self.saved = self.failed = self.skipped = 0;
    self.issue = nil;
    self.navigationItem.rightBarButtonItems = nil;
    [self.spinner startAnimating];
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPShouldSetCookies = NO;
    config.HTTPCookieStorage = nil;
    config.URLCredentialStorage = nil;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    // Pure, bundled parser. No browser, JS network APIs or native objects exposed.
    self.context = [JSContext new];
    JSValue *parser = [self.context evaluateScript:[NSString stringWithUTF8String:SCIEngine]];
    self.iterator = [parser callWithArguments:@[self.name,self.profileID]];
    [self showStatus:@"Lettura del profilo…"];
    [self advance:nil];
}

- (void)advance:(NSDictionary *)reply {
    if (!self.network || ![SCIIdentifier(SCIField(self.network,@"currentUserPK")) isEqual:self.accountID]) {
        [self finish:@"Sessione cambiata. Riapri il profilo."];
        return;
    }
    if (!self.iterator || self.context.exception) { [self finish:@"Errore del lettore profilo"]; return; }
    JSValue *step = [self.iterator invokeMethod:@"next" withArguments:reply ? @[reply] : @[]];
    if (self.context.exception) { [self finish:@"Impossibile verificare il profilo Instagram"]; return; }
    if ([step[@"done"] toBool]) {
        [self finish:self.failed ? [@"Parziale • " stringByAppendingString:self.issue] : @"Download terminato"];
        return;
    }
    NSDictionary *entry = [step[@"value"] toDictionary];
    if (!entry) { [self finish:@"Risposta inattesa"]; return; }
    if (entry[@"request"]) {
        NSInteger token = self.run;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (self.run == token) [self requestPage:entry[@"request"]];
        });
    } else [self process:entry];
}

- (void)nextFile {
    NSInteger token = self.run;
    dispatch_async(dispatch_get_main_queue(),^{ if (self.run == token) [self advance:nil]; });
}

- (void)requestPage:(NSString *)path {
    id network = self.network;
    Class cls = NSClassFromString(@"IGURLRequest");
    id policy = network ? objc_getAssociatedObject(network,&SCIPolicyKey) : nil;
    if (!network || !policy || !cls || ![network respondsToSelector:@selector(currentUserPK)] ||
        ![SCIIdentifier([network currentUserPK]) isEqual:self.accountID]) {
        [self finish:@"Sessione non disponibile. Riapri il profilo dopo aver aggiornato il feed."];
        return;
    }
    NSURL *url = [NSURL URLWithString:[@"https://i.instagram.com/api/v1/" stringByAppendingString:path]];
    if (![url.host isEqual:@"i.instagram.com"] || ![url.path hasPrefix:@"/api/v1/"]) {
        [self finish:@"Percorso non valido"]; return;
    }
    NSInteger token = ++self.run;
    __weak SCIProfileArchive *weakOwner = self;
    void (^complete)(id,BOOL) = ^(id result, BOOL success) {
        dispatch_async(dispatch_get_main_queue(),^{
            SCIProfileArchive *owner = weakOwner;
            if (!owner || owner.run != token) return;
            owner.run++;
            owner.pending = nil;
            if (!success) {
                [owner finish:@"Richiesta Instagram fallita. Controlla rete e accesso."];
                return;
            }
            id data = [result isKindOfClass:NSData.class] ? result : SCIField(result,@"data");
            id page = [data isKindOfClass:NSData.class] ?
                [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : result;
            if (![page isKindOfClass:NSDictionary.class] || [page[@"status"] isEqual:@"fail"]) {
                [owner finish:@"Risposta Instagram non disponibile"]; return;
            }
            // Keep large numeric Instagram IDs exact across the JSCore bridge.
            NSMutableDictionary *payload = [page mutableCopy];
            if ([page[@"user"] isKindOfClass:NSDictionary.class]) {
                NSMutableDictionary *user = [page[@"user"] mutableCopy];
                NSString *pk = SCIIdentifier(user[@"pk_id"] ?: user[@"pk"] ?: user[@"id"]);
                if (pk) user[@"pk_id"] = pk;
                payload[@"user"] = user;
            }
            [owner advance:payload];
        });
    };
    @try {
        NSObject *base = [[cls alloc] initWithURL:url module:@"profile"];
        if (![base respondsToSelector:@selector(HTTPMethod)]) { [self finish:@"Richiesta incompatibile"]; return; }
        id request = [[cls alloc] initWithURL:url HTTPMethod:[base HTTPMethod] module:@"profile" forceIGAPIHeaders:YES];
        if (!request) { [self finish:@"Richiesta non disponibile"]; return; }
        self.pending = [network startRequest:request policy:[policy copy] completionQueue:dispatch_get_main_queue()
            cacheHandler:nil successHandler:^(id response){complete(response,YES);}
            failureHandler:^(id error){complete(nil,NO);}];
    } @catch (NSException *exception) {
        [self finish:@"Versione di Instagram incompatibile"]; return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        SCIProfileArchive *owner = weakOwner;
        if (owner && owner.run == token) [owner finish:@"Tempo di risposta scaduto"];
    });
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(SCIMediaURL(request.URL) ? request : nil);
}

- (void)recordError:(NSString *)reason {
    self.failed++;
    self.issue = reason;
    [self showStatus:reason];
    [self nextFile];
}

- (void)process:(NSDictionary *)entry {
    if (entry[@"info"]) {
        [self showStatus:entry[@"info"]];
        [self nextFile];
        return;
    }
    if (entry[@"error"]) { [self recordError:entry[@"error"]]; return; }
    NSString *path = entry[@"path"];
    NSURL *url = [entry[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:entry[@"url"]] : nil;
    if (!SCIMediaURL(url) || ![path isKindOfClass:NSString.class] ||
        [path rangeOfString:@"^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+){1,2}$" options:NSRegularExpressionSearch].location == NSNotFound) {
        [self recordError:@"Percorso o URL non valido"];
        return;
    }
    BOOL video = [entry[@"video"] boolValue];
    NSURL *base = [[[self.folder URLByAppendingPathComponent:@"SCInsta"]
        URLByAppendingPathComponent:self.name] URLByAppendingPathComponent:path];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *failure = nil;
    if (![fm createDirectoryAtURL:base.URLByDeletingLastPathComponent withIntermediateDirectories:YES
        attributes:nil error:&failure]) {
        [self finish:failure.localizedDescription];
        return;
    }
    NSDictionary *formats = @{@"video/mp4":@"mp4", @"video/quicktime":@"mov", @"image/jpeg":@"jpg",
        @"image/png":@"png", @"image/webp":@"webp", @"image/avif":@"avif", @"image/heic":@"heic"};
    for (NSString *ext in formats.allValues) {
        if ([fm fileExistsAtPath:[base URLByAppendingPathExtension:ext].path]) {
            self.skipped++;
            [self showStatus:@"Verifica file esistenti…"];
            [self nextFile];
            return;
        }
    }
    [self showStatus:[@"Download • " stringByAppendingString:path.pathComponents.firstObject]];
    NSInteger token = self.run;
    [[self.session downloadTaskWithURL:url completionHandler:^(NSURL *temp, NSURLResponse *response, NSError *error) {
        if (self.run != token) return;
        NSInteger code = [(NSHTTPURLResponse *)response statusCode];
        NSString *mime = response.MIMEType.lowercaseString;
        NSString *ext = mime ? formats[mime] : nil;
        if (code == 429) { [self finish:@"Limite Instagram. Riprova più tardi."]; return; }
        if (error.code == NSURLErrorNotConnectedToInternet || error.code == NSURLErrorNetworkConnectionLost) {
            [self finish:@"Connessione interrotta"];
            return;
        }
        if (error || code != 200 || !temp || !ext || ![mime hasPrefix:video ? @"video/" : @"image/"] ||
            ![fm attributesOfItemAtPath:temp.path error:NULL].fileSize) {
            [self recordError:@"File non disponibile"];
            return;
        }
        NSError *writeError = nil;
        if (![fm moveItemAtURL:temp toURL:[base URLByAppendingPathExtension:ext] error:&writeError]) {
            [self finish:writeError.localizedDescription];
            return;
        }
        self.saved++;
        [self showStatus:@"Download in corso • lascia aperta questa schermata"];
        [self nextFile];
    }] resume];
}
@end

// Resolve only the displayed profile, never the active account's session.
static NSString *SCIProfileName(UIViewController *controller) {
    for (NSString *key in @[@"user.username", @"profileUser.username", @"profileUsername"]) {
        @try {
            NSString *value = [controller valueForKeyPath:key];
            if (SCIValidName(value)) return value.lowercaseString;
        } @catch (NSException *exception) {}
    }
    return nil;
}

static void SCIOpenArchive(UIViewController *source, NSString *name) {
    if (!source || !SCIValidName(name)) return;
    id user = SCIField(source,@"user");
    id session = SCIField(source,@"userSession");
    SCINetworkRef *ref = session ? objc_getAssociatedObject(session,&SCINetworkKey) : nil;
    NSString *pk = SCIIdentifier(SCIField(user,@"pk")) ?: SCIIdentifier(SCIField(user,@"userId"));
    if (!pk && [user respondsToSelector:@selector(toUserDict)]) {
        NSDictionary *dict = [user toUserDict];
        if ([dict isKindOfClass:NSDictionary.class]) pk = SCIIdentifier(dict[@"pk"] ?: dict[@"id"]);
    }
    NSString *account = SCIIdentifier(SCIField(session,@"pk"));
    if (!pk || !ref.network || !account) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Profilo non disponibile"
            message:@"Aggiorna il feed e riapri il profilo." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [source presentViewController:alert animated:YES completion:nil];
        return;
    }
    SCIProfileArchive *archive = [SCIProfileArchive new];
    archive.network = ref.network;
    archive.profileID = pk;
    archive.accountID = account;
    archive.name = name.lowercaseString;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:archive];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [source presentViewController:nav animated:YES completion:nil];
}

static void SCIAddArchiveButton(UIViewController *controller) {
    if (![controller isKindOfClass:UIViewController.class]) return;
    for (UIView *view in controller.view.subviews) {
        if ([view.accessibilityIdentifier isEqual:@"SCInsta.ProfileArchive"]) {
            [controller.view bringSubviewToFront:view];
            return;
        }
    }
    __weak UIViewController *source = controller;
    UIAction *action = [UIAction actionWithTitle:@"Scarica profilo" image:nil identifier:nil handler:^(UIAction *sender) {
        UIViewController *screen = source;
        if (!screen || screen.presentedViewController) return;
        NSString *name = SCIProfileName(screen);
        if (name) { SCIOpenArchive(screen,name); return; }
        UIAlertController *prompt = [UIAlertController alertControllerWithTitle:@"Scarica profilo"
            message:@"Verifica il nome utente del profilo aperto." preferredStyle:UIAlertControllerStyleAlert];
        [prompt addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder = @"Nome utente senza @";
            field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.autocorrectionType = UITextAutocorrectionTypeNo;
            if (SCIValidName(screen.navigationItem.title)) field.text = screen.navigationItem.title;
        }];
        [prompt addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
        __weak UIAlertController *weakPrompt = prompt;
        [prompt addAction:[UIAlertAction actionWithTitle:@"Scarica" style:UIAlertActionStyleDefault handler:^(UIAlertAction *item) {
            NSString *input = weakPrompt.textFields.firstObject.text;
            SCIOpenArchive(source,input);
        }]];
        [screen presentViewController:prompt animated:YES completion:nil];
    }];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:action];
    button.accessibilityIdentifier = @"SCInsta.ProfileArchive";
    button.accessibilityLabel = @"Scarica profilo";
    [button setTitle:@" Scarica profilo " forState:UIControlStateNormal];
    [button setImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"] forState:UIControlStateNormal];
    button.backgroundColor = UIColor.systemBlueColor;
    button.tintColor = UIColor.whiteColor;
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    button.layer.cornerRadius = 22;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [controller.view addSubview:button];
    UILayoutGuide *safe = controller.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [button.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [button.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [button.widthAnchor constraintGreaterThanOrEqualToConstant:162],
        [button.heightAnchor constraintEqualToConstant:44]
    ]];
}

%hook IGProfileViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (@available(iOS 14.0, *)) {
        SCIAddArchiveButton((UIViewController *)self);
    }
}
%end

%hook IGScopedNetworker
- (void)configureOnceWithUserSession:(id)session {
    %orig;
    SCINetworkRef *ref = [SCINetworkRef new];
    ref.network = self;
    if (session) objc_setAssociatedObject(session,&SCINetworkKey,ref,OBJC_ASSOCIATION_RETAIN);
}
- (id)startAPIRequest:(id)request policy:(id)policy completionQueue:(id)queue cacheHandler:(id)cache bytesSentHandler:(id)sent firstByteFlushedHandler:(id)first lastByteAckedHandler:(id)last parsingHandler:(id)parse successHandler:(id)success failureHandler:(id)failure {
    SCIObservePolicy(self,policy);
    return %orig;
}
- (id)startAPIRequest:(id)request policy:(id)policy successHandler:(id)success failureHandler:(id)failure {
    SCIObservePolicy(self,policy);
    return %orig;
}
- (id)startAPIRequest:(id)request policy:(id)policy completionQueue:(id)queue cacheHandler:(id)cache parsingHandler:(id)parse successHandler:(id)success failureHandler:(id)failure {
    SCIObservePolicy(self,policy);
    return %orig;
}
%end
