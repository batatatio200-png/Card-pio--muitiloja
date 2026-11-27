sub init()
    m.background = m.top.FindNode("background")
    m.brand = m.top.FindNode("brand")
    m.eyebrow = m.top.FindNode("eyebrow")
    m.title = m.top.FindNode("title")
    m.description = m.top.FindNode("description")
    m.stageTitle = m.top.FindNode("stageTitle")
    m.stageBody = m.top.FindNode("stageBody")
    m.status = m.top.FindNode("status")
    m.controls = m.top.FindNode("controls")
    m.brand.uri = "pkg:/images/tio-batata-logo.png"
    m.brand.loadDisplayMode = "scaleToFit"
    m.page = 0
    m.eyebrow.text = "PAINEL MULTILOJA  •  ROKU"
    m.title.text = "Tio Batata TV"
    m.description.text = "Primeira etapa do aplicativo nativo para Roku. Esta prévia local não se conecta à loja nem altera telas, pareamentos ou licenças."
    m.status.text = "PRÉVIA LOCAL  •  SEM CONEXÃO COM PRODUÇÃO"
    m.controls.text = "Use ◀ e ▶ no controle para navegar. OK retorna ao início."
    showPage()
    m.top.SetFocus(true)
end sub

sub showPage()
    if m.page = 0 then
        m.stageTitle.text = "Estrutura nativa pronta para validar no Roku"
        m.stageBody.text = "O canal foi iniciado em SceneGraph/BrightScript e traz a identidade Tio Batata. A programação, os vídeos e os pedidos ainda não estão conectados nesta etapa."
    else if m.page = 1 then
        m.stageTitle.text = "Próxima etapa: vínculo com uma tela autorizada"
        m.stageBody.text = "Antes de ler uma programação real, vamos definir como o Roku será licenciado e pareado sem reaproveitar nem consumir uma licença existente por engano."
    else
        m.stageTitle.text = "Validação em aparelho físico"
        m.stageBody.text = "Depois da aprovação do fluxo de licença, instalamos o pacote em um Roku real e testamos imagem, vídeo, atualização e retorno após perda de rede."
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "right" then
        m.page = (m.page + 1) mod 3
        showPage()
        return true
    else if key = "left" then
        m.page = (m.page + 2) mod 3
        showPage()
        return true
    else if key = "OK" then
        m.page = 0
        showPage()
        return true
    end if
    return false
end function
