' DRAFT / SANDBOX ONLY. This local shell performs no pairing or network access.
sub Main()
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
    scene = screen.CreateScene("RokuDraftScene")
    screen.Show()

    while true
        message = Wait(0, port)
        if Type(message) = "roSGScreenEvent" and message.IsScreenClosed() then
            return
        end if
    end while
end sub
