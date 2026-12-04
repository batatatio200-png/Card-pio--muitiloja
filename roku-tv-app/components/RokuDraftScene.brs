sub init()
    m.titleLabel = m.top.findNode("titleLabel")
    m.descriptionLabel = m.top.findNode("descriptionLabel")
    m.positionLabel = m.top.findNode("positionLabel")
    m.statusLabel = m.top.findNode("statusLabel")
    m.pausedLabel = m.top.findNode("pausedLabel")
    m.errorLabel = m.top.findNode("errorLabel")
    m.timer = m.top.findNode("slideTimer")
    m.timer.observeField("fire", "onSlideTimer")
    m.index = 0
    m.paused = false
    m.items = loadDemoPlaylist()
    m.top.setFocus(true)

    if m.items = invalid or m.items.count() = 0 then
        m.titleLabel.text = "Nenhuma programação local disponível"
        m.descriptionLabel.text = "Confira o arquivo content/demo-playlist.json dentro do pacote."
        m.positionLabel.text = ""
        m.errorLabel.text = "FALHA AO ABRIR O FIXTURE LOCAL"
        m.errorLabel.visible = true
        return
    end if

    showCurrentItem()
end sub

function loadDemoPlaylist() as Object
    raw = ReadAsciiFile("pkg:/content/demo-playlist.json")
    if raw = invalid or raw = "" then return []

    parsed = ParseJson(raw)
    if Type(parsed) <> "roArray" then return []
    return parsed
end function

sub showCurrentItem()
    if m.items = invalid or m.items.count() = 0 then return

    item = m.items[m.index]
    title = item.title
    description = item.description
    seconds = item.durationSeconds

    if title = invalid or title = "" then title = "Demonstração local"
    if description = invalid then description = ""
    if seconds = invalid then seconds = 12
    seconds = Int(seconds)
    if seconds < 5 then seconds = 5
    if seconds > 300 then seconds = 300

    m.titleLabel.text = title
    m.descriptionLabel.text = description
    m.positionLabel.text = "TELA " + StrI(m.index + 1) + " / " + StrI(m.items.count()) + "     •     " + StrI(seconds) + " s"
    m.statusLabel.text = "SANDBOX LOCAL • sem conexão com loja, conta ou servidor"
    m.pausedLabel.visible = m.paused

    m.timer.control = "stop"
    if not m.paused then
        m.timer.duration = seconds
        m.timer.control = "start"
    end if
end sub

sub onSlideTimer()
    if m.paused or m.items = invalid or m.items.count() = 0 then return
    m.index = (m.index + 1) mod m.items.count()
    showCurrentItem()
end sub

sub moveBy(delta as Integer)
    if m.items = invalid or m.items.count() = 0 then return
    m.index = (m.index + delta + m.items.count()) mod m.items.count()
    showCurrentItem()
end sub

sub togglePause()
    if m.items = invalid or m.items.count() = 0 then return
    m.paused = not m.paused
    showCurrentItem()
    if m.paused then
        m.statusLabel.text = "PAUSADO • somente fixture local"
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false

    if key = "right" or key = "down" then
        moveBy(1)
        return true
    else if key = "left" or key = "up" then
        moveBy(-1)
        return true
    else if key = "OK" then
        togglePause()
        return true
    else if key = "options" then
        m.errorLabel.visible = not m.errorLabel.visible
        if m.errorLabel.visible then
            m.errorLabel.text = "DEMO LOCAL: setas navegam • OK pausa/continua • avançar automático após o tempo do item"
        else
            m.errorLabel.text = ""
        end if
        return true
    end if

    return false
end function
