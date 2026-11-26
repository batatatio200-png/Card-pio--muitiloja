sub init()
    m.statusButton = m.top.findNode("statusButton")
    m.pairingButton = m.top.findNode("pairingButton")
    m.statusButton.SetFocus(true)
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false

    if key = "right" or key = "down" then
        m.pairingButton.SetFocus(true)
        return true
    else if key = "left" or key = "up" then
        m.statusButton.SetFocus(true)
        return true
    else if key = "OK" then
        ' Deliberately inert: no pairing, playback, or account action exists.
        return true
    end if

    return false
end function
