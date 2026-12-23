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
    weatherPrefix = "https://api.open-meteo.com/v1/forecast"
    isWeatherRequest = Left(req.path, Len(weatherPrefix)) = weatherPrefix
    if isWeatherRequest then
        if UCase(req.method) <> "GET" then
            result.error = "Somente GET é permitido para a previsão do tempo."
            m.top.result = result
            return
        end if
        transfer.AddHeader("Accept", "application/json")
        transfer.SetUrl(req.path)
    else
        transfer.AddHeader("apikey", "sb_publishable_3i0NByMY7XvAYirM30X8Lg_cbVbCT33")
        transfer.AddHeader("Authorization", "Bearer sb_publishable_3i0NByMY7XvAYirM30X8Lg_cbVbCT33")
        transfer.AddHeader("Accept", "application/json")
        transfer.AddHeader("Content-Type", "application/json")
        transfer.SetUrl("https://ghwzufzxshigdglyqksj.supabase.co/rest/v1/" + req.path)
    end if

    method = UCase(req.method)
    if method = "POST" then
        started = transfer.AsyncPostFromString(FormatJson(req.body))
    else
        started = transfer.AsyncGetToString()
    end if
    if not started then
        result.error = "O Roku não iniciou a requisição HTTP."
        m.top.result = result
        return
    end if

    event = wait(10000, port)
    if event = invalid then
        transfer.AsyncCancel()
        result.error = "Tempo limite de 10 segundos aguardando resposta HTTP do Roku."
        m.top.result = result
        return
    end if
    if Type(event) <> "roUrlEvent" then
        transfer.AsyncCancel()
        result.error = "O Roku retornou um evento de rede inesperado: " + Type(event)
        m.top.result = result
        return
    end if

    result.code = event.GetResponseCode()
    raw = event.GetString()
    if raw = invalid or raw = "" then
        result.error = event.GetFailureReason()
        if result.error = invalid or result.error = "" then result.error = "O servidor retornou a resposta vazia."
    else
        result.data = ParseJson(raw)
        if result.data = invalid then result.error = "O servidor respondeu, mas o conteúdo não é JSON válido."
    end if
    if result.code < 200 or result.code >= 300 then
        result.error = "HTTP " + StrI(result.code)
        reason = event.GetFailureReason()
        if reason <> invalid and reason <> "" then result.error = result.error + ": " + reason
    end if
    m.top.result = result
end sub
