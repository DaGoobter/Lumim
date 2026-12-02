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
    screen.show()
    if args <> invalid and args.contentId <> invalid then scene.launchItem = args.contentId
    while true
        msg = wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.isScreenClosed() then return
    end while
end sub
