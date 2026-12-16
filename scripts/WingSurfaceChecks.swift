import Foundation

/// Synthetic Accessibility paths only. No permission or external UI is used.
@main enum SurfaceChecks {
    static func main() {
        let window = WingHit("AXWindow")
        let web = WingHit("AXWebArea",url:"https://example.org/docs")
        let group = WingHit("AXGroup")
        let text = WingHit("AXStaticText",names:["Read guide"])
        let link = WingHit("AXLink",url:"https://example.org/guide",pressable:true)
        let search = WingHit("AXButton",names:["Search"],pressable:true)
        let path = [text,link,group,web,WingHit("AXScrollArea"),window]
        func resolve(_ nodes: [WingHit], app: String = "org.example.browser") -> WingHit.Match? {
            WingHit.match(nodes, app: app)
        }
        let hit = resolve(path)!
        precondition(hit.name == "Read guide" && hit.index == 1 && !hit.repeatRequired)
        for app in ["com.apple.Safari","com.google.Chrome","org.mozilla.firefox","org.example.browser"] {
            precondition(resolve(path,app:app) == hit)
            precondition(resolve([search,web,window],app:app)?.repeatRequired == false)
        }
        let mirrored = WingHit("AXStaticText",names:["Read guide"],pressable:true)
        precondition(resolve([mirrored,link,web,window])?.name == "Read guide")
        let conflicting = WingHit("AXImage",names:["Photo"],url:"https://example.org/other",pressable:true)
        precondition(resolve([conflicting,link,web,window]) == nil)
        precondition(resolve([WingHit("AXCheckBox",names:["Search"],pressable:true),window])?.repeatRequired == true)
        let changedLink = WingHit("AXLink",url:"https://example.org/different",pressable:true)
        precondition(resolve([text,changedLink,group,web,WingHit("AXScrollArea"),window]) != hit)
        let moved = WingHit("AXWebArea",url:"https://example.org/other")
        precondition(resolve([text,link,group,moved,WingHit("AXScrollArea"),window]) != hit)
        for role in ["AXButton","AXCheckBox","AXRadioButton","AXSwitch","AXMenuButton","AXTab","AXPopUpButton",
                     "AXDisclosureTriangle","AXCell","AXRow","AXMenuItem"] {
            let control = WingHit(role,names:["Custom view"],pressable:true)
            precondition(resolve([control,group,window],app:"org.example.editor")?.repeatRequired == true)
            precondition(resolve([control,web,window])?.repeatRequired == true)
        }
        for name in ["Buy now","Send message","Allow","Delete item","ＰＡＹ","Sign in","Upload","Confirm","", "   "] {
            precondition(resolve([WingHit("AXButton",names:[name],pressable:true),web,window]) == nil)
        }
        for url in ["file:///tmp/a", "javascript:alert(1)", "mailto:a@example.org", "https://name:pw@example.org/",
                    "https://example.org/%64elete", "https://example.org/?action=buy", "data:text/html,page", ""] {
            precondition(resolve([text,WingHit("AXLink",url:url,pressable:true),web,window]) == nil)
        }
        for denied in [[search,web,web,window], [link,web,window], [search,group],
                       [search,WingHit("AXSheet"),window], [search,WingHit("AXGroup",protected:true),window],
                       [WingHit("AXTextField"),search,window], [search,link,web,window],
                       [WingHit("AXButton",names:["Home"],enabled:false,pressable:true),window],
                       [WingHit("AXButton",names:["Home"]),window],
                       [WingHit("AXButton",names:["Home","Delete"],pressable:true),window],
                       [search]+Array(repeating:group,count:36)+[window]] {
            precondition(resolve(denied) == nil)
        }
        precondition(resolve([search,window],app:"com.apple.systempreferences") == nil)
        var gate = WingIntent()
        let a = UUID(), b = UUID()
        precondition(gate.confirm(a,via:.voice,repeatRequired:false,now:0))
        precondition(!gate.confirm(a,via:.voice,repeatRequired:true,now:1))
        precondition(!gate.confirm(a,via:.pinch,repeatRequired:true,now:2))
        precondition(!gate.confirm(b,via:.voice,repeatRequired:true,now:3))
        precondition(!gate.confirm(b,via:.voice,repeatRequired:true,now:8))
        precondition(gate.confirm(b,via:.voice,repeatRequired:true,now:9))
        precondition(!gate.confirm(b,via:.pinch,repeatRequired:true,now:10))
        precondition(gate.confirm(b,via:.pinch,repeatRequired:true,now:11))
        print("Synthetic native and website targeting, destination changes and repeat confirmation passed")
    }
}
