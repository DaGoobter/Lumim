' Huefin for Roku: starts the screen and the main scene, then waits until the app is closed.
sub Main(args as Dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.setMessagePort(port)
    g = screen.getGlobalNode()
    g.addFields({
        server: "", token: "", userId: "", userName: "", serverName: "",
        appVersion: "0.4.1", seerrBase: "", seerrCookie: "", seerrVia: false, toast: ""
    })
    scene = screen.CreateScene("MainScene")
    ' Voice and search can open something in Huefin while it's already running.
    input = CreateObject("roInput")
    input.setMessagePort(port)
    ' Memory watch (Roku certification): Roku warns the app before it runs short, and Huefin lets go of what it can
    ' instead of being closed by the system. Older Roku OS without these calls just skips this.
    memory = CreateObject("roAppMemoryMonitor")
    if memory <> invalid
        memory.SetMessagePort(port)
        memory.EnableMemoryWarningEvent(true)
        if FindMemberFunction(memory, "EnableLowGeneralMemoryEvent") <> invalid then memory.EnableLowGeneralMemoryEvent(true)
        if FindMemberFunction(memory, "GetChannelAvailableMemory") <> invalid
            print "Memory: "; memory.GetChannelAvailableMemory(); " KB free of "; memory.GetChannelMemoryLimit(); " KB ("; memory.GetMemoryLimitPercent(); "% used)"
        end if
    end if
    screen.show()
    if args <> invalid and args.contentId <> invalid then scene.launchItem = args.contentId
    while true
        msg = wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.isScreenClosed()
            return
        else if type(msg) = "roInputEvent"
            info = msg.getInfo()
            if info <> invalid and info.contentId <> invalid then scene.launchItem = info.contentId
        else if type(msg) = "roAppMemoryNotificationEvent" or type(msg) = "roDeviceInfoEvent"
            ' Running low: drop cached images (they reload as needed) and note it for problem reports.
            if memory <> invalid and FindMemberFunction(memory, "GetMemoryLimitPercent") <> invalid then print "Memory warning: "; memory.GetMemoryLimitPercent(); "% of the app's limit in use"
            scene.lowMemory = true
        end if
    end while
end sub
