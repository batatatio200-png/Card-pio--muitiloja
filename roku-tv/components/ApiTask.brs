sub init()
    m.top.functionName = "executeRequest"
end sub

sub executeRequest()
    req = m.top.request
    result = { request: req, code: 0, data: invalid, error: "" }
    if req = invalid or req.path = invalid then
        result.error = "Requisição incompleta"
        m.top.result = result
        return
    end if

    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.InitClientCertificates()
    transfer.SetTimeout(12000)
    transfer.AddHeader("apikey", "sb_publishable__tqSzPccUEuhSAvo63h_7w_dMS2-Q0X")
    transfer.AddHeader("Authorization", "Bearer sb_publishable__tqSzPccUEuhSAvo63h_7w_dMS2-Q0X")
    transfer.AddHeader("Accept", "application/json")
    transfer.AddHeader("Content-Type", "application/json")
    transfer.SetUrl("https://ejsiymcevzdxeefptvmq.supabase.co/rest/v1/" + req.path)

    method = UCase(req.method)
    if method = "POST" then
        started = transfer.AsyncPostFromString(FormatJson(req.body))
    else
        started = transfer.AsyncGetToString()
    end if
    if not started then
        result.error = "O Roku não iniciou a conexão HTTPS"
        m.top.result = result
        return
    end if

    event = wait(15000, port)
    if event = invalid then
        result.error = "Tempo limite: o Roku não recebeu resposta do ambiente TEST"
        m.top.result = result
        return
    end if
    if Type(event) <> "roUrlEvent" then
        result.error = "Resposta de rede inesperada do Roku"
        m.top.result = result
        return
    end if

    result.code = event.GetResponseCode()
    raw = event.GetString()
    if raw = invalid or raw = "" then
        if result.code < 200 or result.code >= 300 then
            result.error = "Resposta HTTP sem conteúdo"
        end if
    else
        result.data = ParseJson(raw)
        if result.data = invalid then result.error = "Resposta JSON inválida"
        if result.code < 200 or result.code >= 300 then result.error = "Erro HTTP do ambiente TEST"
    end if
    m.top.result = result
end sub
