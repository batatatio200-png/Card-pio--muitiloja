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
        raw = transfer.PostFromString(FormatJson(req.body))
    else
        raw = transfer.GetToString()
    end if
    result.code = transfer.GetResponseCode()

    if raw = invalid or raw = "" then
        if result.code < 200 or result.code >= 300 then
            result.error = "Serviço indisponível (" + result.code.ToStr() + ")"
        end if
    else
        result.data = ParseJson(raw)
        if result.code < 200 or result.code >= 300 then
            result.error = "Não foi possível conectar (" + result.code.ToStr() + ")"
        end if
    end if
    m.top.result = result
end sub
