' Huefin for Roku: starts the screen and the main scene, then waits until the app is closed.
sub Main(args as Dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.setMessagePort(port)
    g = screen.getGlobalNode()
    g.addFields({
        server: "", token: "", userId: "", userName: "", serverName: "",
        appVersion: "0.4.1", seerrBase: "", seerrCookie: "", toast: ""
    })
    scene = screen.CreateScene("MainScene")
    ' Voice and search can open something in Huefin while it's already running.
    input = CreateObject("roInput")
    input.setMessagePort(port)
    screen.show()
    if args <> invalid and args.contentId <> invalid then scene.launchItem = args.contentId
    while true
        msg = wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.isScreenClosed()
            return
        else if type(msg) = "roInputEvent"
            info = msg.getInfo()
            if info <> invalid and info.contentId <> invalid then scene.launchItem = info.contentId
        end if
    end while
end sub
