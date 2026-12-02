sub init()
    m.top.functionName = "doRequest"
end sub

sub doRequest()
    req = m.top.request
    resp = { code: 0, json: invalid, text: "", cookie: "", tag: req.tag }
    xfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    xfer.SetMessagePort(port)
    xfer.SetUrl(req.url)
    xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    xfer.InitClientCertificates()
    xfer.EnableEncodings(true)
    xfer.RetainBodyOnError(true)
    if req.headers <> invalid
        for each k in req.headers
            xfer.AddHeader(k, req.headers[k])
        end for
    end if
    method = "GET"
    if req.method <> invalid and req.method <> "" then method = req.method
    xfer.SetRequest(method)
    started = false
    if method = "GET"
        started = xfer.AsyncGetToString()
    else
        body = ""
        if req.body <> invalid then body = req.body
        xfer.AddHeader("Content-Type", "application/json")
        started = xfer.AsyncPostFromString(body)
    end if
    if not started
        resp.code = -1
        m.top.response = resp
        return
    end if
    timeout = 20000
    if req.timeout <> invalid then timeout = req.timeout
    msg = wait(timeout, port)
    if type(msg) = "roUrlEvent"
        resp.code = msg.GetResponseCode()
        resp.text = msg.GetString()
        if resp.text <> invalid and resp.text <> ""
            first = Left(resp.text, 1)
            if first = "{" or first = "[" then resp.json = ParseJson(resp.text)
        end if
        hdrs = msg.GetResponseHeadersArray()
        if hdrs <> invalid
            for each hh in hdrs
                for each k in hh
                    if LCase(k) = "set-cookie"
                        v = hh[k]
                        if Left(v, 12) = "connect.sid=" then resp.cookie = v.Split(";")[0]
                    end if
                end for
            end for
        end if
    else
        xfer.AsyncCancel()
        resp.code = -2
    end if
    m.top.response = resp
end sub
