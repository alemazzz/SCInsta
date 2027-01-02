#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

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

@interface SCIProfileArchive : UIViewController <UIDocumentPickerDelegate, WKNavigationDelegate, NSURLSessionTaskDelegate>
@property(nonatomic,copy) NSString *name, *issue;
@property(nonatomic,strong) NSURL *folder;
@property(nonatomic,strong) WKWebView *web;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic) NSInteger saved, skipped, failed, run;
@property(nonatomic) BOOL started, running;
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
    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:[WKWebViewConfiguration new]];
    self.web.navigationDelegate = self;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.status,self.web]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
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
    self.running = NO;
    [self.session invalidateAndCancel];
    self.session = nil;
    self.web.userInteractionEnabled = YES;
}
- (void)closeArchive {
    [self stop];
    [self.web stopLoading];
    self.web.navigationDelegate = nil;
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
    UIBarButtonItem *login = [[UIBarButtonItem alloc] initWithTitle:@"Accedi"
        style:UIBarButtonItemStylePlain target:self action:@selector(login)];
    self.navigationItem.rightBarButtonItems = @[retry,login];
}
- (void)login {
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://www.instagram.com/accounts/login/"]]];
}
- (void)loadProfile {
    [self stop];
    self.saved = self.failed = self.skipped = 0;
    self.issue = nil;
    self.status.text = @"Apertura di Instagram…\nSe richiesto, accedi qui e tocca Riprova.";
    self.navigationItem.rightBarButtonItems = nil;
    NSString *url = [NSString stringWithFormat:@"https://www.instagram.com/%@/",self.name];
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:url]]];
}

- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    NSURL *url = action.request.URL;
    BOOL allowed = [url.scheme isEqual:@"https"] && ([url.host isEqual:@"instagram.com"] ||
        [url.host hasSuffix:@".instagram.com"]);
    handler(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) [self finish:@"Apertura di Instagram fallita"];
}
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self webView:web didFailProvisionalNavigation:navigation withError:error];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web {
    [self finish:@"Pagina chiusa da iOS"];
}
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation {
    if (self.running) { [self finish:@"Pagina cambiata"]; return; }
    if (![web.URL.host isEqual:@"www.instagram.com"] ||
        ![web.URL.lastPathComponent.lowercaseString isEqual:self.name]) {
        [self finish:@"Accedi a Instagram e tocca Riprova"];
        return;
    }
    self.navigationItem.rightBarButtonItems = nil;
    self.running = YES;
    web.userInteractionEnabled = NO;
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPShouldSetCookies = NO;
    config.HTTPCookieStorage = nil;
    config.URLCredentialStorage = nil;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    [self showStatus:@"Lettura del profilo…"];
    [self next:YES];
}

- (void)next:(BOOL)first {
    NSInteger token = self.run;
    NSString *script = @"try { const r=await globalThis.iterator.next(); return r.done ? {done:true} : r } catch(e) { return {stop:e.message} }";
    if (first) {
        NSString *setup = [NSString stringWithFormat:@"globalThis.iterator = %s(name, async path => {"
            "if(location.origin !== 'https://www.instagram.com') throw Error('Pagina non valida');"
            "await new Promise(r=>setTimeout(r,900));"
            "const controller=new AbortController(), timer=setTimeout(()=>controller.abort(),30000);"
            "try { const response=await fetch('/api/v1/'+path,{signal:controller.signal,"
            "headers:{'X-IG-App-ID':'936619743392459'},credentials:'same-origin'});"
            "if(response.status===429) throw Object.assign(Error('Limite Instagram. Riprova più tardi.'),{fatal:true});"
            "if([401,403].includes(response.status)||response.redirected) throw Object.assign(Error('Verifica l’accesso a Instagram'),{fatal:true});"
            "if(!response.ok) throw Error('HTTP '+response.status);"
            "const data=await response.json();"
            "if(data.status==='fail') throw Object.assign(Error('Richiesta rifiutata da Instagram'),{fatal:true});"
            "return data; } finally {clearTimeout(timer)} });\n",SCIEngine];
        script = [setup stringByAppendingString:script];
    }
    __weak SCIProfileArchive *weakSelf = self;
    [self.web callAsyncJavaScript:script arguments:@{@"name":self.name} inFrame:nil
        inContentWorld:WKContentWorld.defaultClientWorld completionHandler:^(id result, NSError *error) {
        SCIProfileArchive *owner = weakSelf;
        if (!owner || owner.run != token) return;
        if (error || ![result isKindOfClass:NSDictionary.class]) {
            [owner finish:@"Errore di lettura. Controlla l’accesso web."];
        } else if (result[@"stop"]) {
            [owner finish:result[@"stop"]];
        } else if ([result[@"done"] boolValue]) {
            [owner finish:owner.failed ? [@"Parziale • " stringByAppendingString:owner.issue] : @"Download terminato"];
        } else {
            [owner process:result[@"value"]];
        }
    }];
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
    [self next:NO];
}

- (void)process:(NSDictionary *)entry {
    if (entry[@"info"]) {
        [self showStatus:entry[@"info"]];
        [self next:NO];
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
            [self next:NO];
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
        [self next:NO];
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
    SCIProfileArchive *archive = [SCIProfileArchive new];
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
