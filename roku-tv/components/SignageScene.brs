sub init()
    m.brand = m.top.FindNode("brand")
    m.eyebrow = m.top.FindNode("eyebrow")
    m.title = m.top.FindNode("title")
    m.description = m.top.FindNode("description")
    m.stageTitle = m.top.FindNode("stageTitle")
    m.pairCode = m.top.FindNode("pairCode")
    m.stageBody = m.top.FindNode("stageBody")
    m.status = m.top.FindNode("status")
    m.controls = m.top.FindNode("controls")
    m.ordersTitle = m.top.FindNode("ordersTitle")
    m.ordersBody = m.top.FindNode("ordersBody")
    m.ordersCard = m.top.FindNode("ordersCard")
    m.clock = m.top.FindNode("clock")
    m.clockDate = m.top.FindNode("clockDate")
    m.weather = m.top.FindNode("weather")
    m.clockTimer = m.top.FindNode("layoutClockTimer")
    m.weatherTimer = m.top.FindNode("layoutWeatherTimer")
    m.clockTimer.observeField("fire", "onLayoutClockTimer")
    m.weatherTimer.observeField("fire", "onLayoutWeatherTimer")
    m.slideImage = m.top.FindNode("slideImage")
    m.slideVideo = m.top.FindNode("slideVideo")
    m.brand.uri = "pkg:/images/tio-batata-logo.png"
    m.brand.loadDisplayMode = "scaleToFit"
    m.slideImage.visible = false
    m.slideVideo.visible = false
    m.ordersCard.visible = false
    m.ordersTitle.visible = false
    m.ordersBody.visible = false
    m.slideVideo.observeField("state", "onVideoState")
    m.eyebrow.visible = false
    m.title.text = "Tio Batata TV Roku"
    m.description.visible = false
    m.stageTitle.text = "Preparando um código temporário…"
    m.pairCode.text = ""
    m.pairCode.visible = true
    m.stageBody.translation = [775, 365]
    m.stageBody.text = "O código é de uso único e expira em cinco minutos."
    m.status.text = "BUILD 17 • watchdog SceneGraph conectado. Iniciando ambiente PRODUÇÃO…"
    m.controls.text = "Pressione OK para gerar outro código quando o atual expirar."
    m.pending = false
    m.paired = false
    m.requestBusy = false
    m.canRetry = false
    m.resumeCheck = false
    m.licensePaused = false
    m.pollCount = 0
    m.terminalId = ""
    m.deviceToken = ""
    m.registry = CreateObject("roRegistrySection", "TioBatataRokuProduction")
    m.items = []
    m.orders = []
    m.playOrder = []
    m.playlistRandom = false
    m.forcePlaylistReload = false
    m.hasScheduleRules = false
    m.currentItemIndex = 0
    m.lastPlayedItemIndex = -1
    m.slideIndex = 0
    rebuildPlayOrder()
    m.slidesSinceOrders = 0
    m.showingOrders = false
    m.orderPage = 0
    m.ordersSignature = ""
    m.pairTimer = CreateObject("roSGNode", "Timer")
    m.pairTimer.duration = 2.5
    m.pairTimer.repeat = true
    m.pairTimer.observeField("fire", "onPairTimer")
    m.licenseTimer = CreateObject("roSGNode", "Timer")
    m.licenseTimer.duration = 60
    m.licenseTimer.repeat = true
    m.licenseTimer.observeField("fire", "onLicenseTimer")
    m.orderTimer = CreateObject("roSGNode", "Timer")
    m.orderTimer.duration = 2
    m.orderTimer.repeat = true
    m.orderTimer.observeField("fire", "onOrderTimer")
    m.slideTimer = CreateObject("roSGNode", "Timer")
    m.slideTimer.repeat = false
    m.slideTimer.observeField("fire", "onSlideTimer")
    m.watchdog = CreateObject("roSGNode", "Timer")
    m.watchdog.duration = 18
    m.watchdog.repeat = false
    m.watchdog.observeField("fire", "onRequestWatchdog")
    m.top.AppendChild(m.pairTimer)
    m.top.AppendChild(m.licenseTimer)
    m.top.AppendChild(m.orderTimer)
    m.top.AppendChild(m.slideTimer)
    m.top.AppendChild(m.watchdog)
    m.diagnosticVersion = "BUILD 17 • store clock and weather layout"
    m.top.SetFocus(true)
    savedTerminal = m.registry.Read("terminal_id")
    savedToken = m.registry.Read("device_token")
    if savedTerminal <> invalid and savedTerminal <> "" and savedToken <> invalid and savedToken <> "" then
        m.terminalId = savedTerminal
        m.deviceToken = savedToken
        m.resumeCheck = true
        m.stageTitle.text = "Verificando vínculo Roku salvo"
        m.stageBody.text = "Validando o acesso com o servidor antes de carregar a programação."
        requestApi("POST", "rpc/get_roku_tv_terminal_content", { p_terminal_id: m.terminalId, p_device_token: m.deviceToken }, "verifyLicense")
    else
        createPairingRequest()
    end if
end sub

sub requestApi(method as String, path as String, body, action as String)
    if m.requestBusy then return
    task = CreateObject("roSGNode", "ApiTask")
    m.top.AppendChild(task)
    task.observeField("result", "onApiResponse")
    task.observeField("state", "onApiTaskState")
    task.observeField("failureReason", "onApiTaskFailure")
    task.request = { method: method, path: path, body: body, action: action }
    m.requestBusy = true
    m.currentAction = action
    m.requestStartedAt = CreateObject("roTimespan")
    m.requestStartedAt.Mark()
    m.currentTask = task
    m.status.text = "BUILD 17 • enviando solicitação ao Supabase PRODUÇÃO…"
    m.watchdog.control = "stop"
    task.control = "RUN"
    m.watchdog.control = "start"
end sub

sub onApiTaskState(event as Object)
    value = event.GetData()
    if value = "failed" and m.requestBusy then
        m.watchdog.control = "stop"
        m.requestBusy = false
        m.canRetry = true
        m.stageTitle.text = "A tarefa de rede do Roku falhou"
        m.status.text = "BUILD 17 • falha da Task; pressione OK para tentar novamente."
    end if
end sub

sub onApiTaskFailure(event as Object)
    value = event.GetData()
    if value <> invalid and value <> "" then m.status.text = "BUILD 17 • Task: " + value
end sub

sub onRequestWatchdog(event as Object)
    if not m.requestBusy then return
    stateText = "sem callback"
    if m.currentTask <> invalid then
        currentState = m.currentTask.state
        if currentState <> invalid then stateText = currentState
        if m.currentTask.result <> invalid then
            handleApiResponse(m.currentTask.result)
            return
        end if
        if m.currentTask.failureReason <> invalid and m.currentTask.failureReason <> "" then
            stateText = stateText + ": " + m.currentTask.failureReason
        end if
    end if
    m.requestBusy = false
    m.canRetry = true
    m.stageTitle.text = "A solicitação não terminou"
    m.stageBody.text = "A Task Roku não devolveu uma resposta dentro do limite. Confira o Wi-Fi e pressione OK para tentar novamente."
    m.status.text = "BUILD 17 • diagnóstico da Task: " + stateText
end sub

sub createPairingRequest()
    m.canRetry = false
    m.pending = false
    m.paired = false
    m.resumeCheck = false
    m.terminalId = ""
    m.deviceToken = ""
    m.registry.Delete("terminal_id")
    m.registry.Delete("device_token")
    m.registry.Flush()
    m.pollCount = 0
    m.pairTimer.control = "stop"
    m.licenseTimer.control = "stop"
    m.orderTimer.control = "stop"
    m.slideTimer.control = "stop"
    m.slideVideo.control = "stop"
    m.slideVideo.visible = false
    m.slideImage.visible = false
    m.pairCode.visible = true
    m.stageTitle.text = "Gerando seu código de pareamento"
    m.pairCode.text = ""
    m.stageBody.translation = [775, 365]
    m.stageBody.text = "Um administrador precisará confirmar o código no ADM."
    m.status.text = "Solicitando código e credencial própria para este Roku no ambiente PRODUÇÃO…"
    requestApi("POST", "rpc/create_roku_tv_pairing_request", { p_terminal_name: "Tio Batata Roku" }, "createPairing")
end sub

sub onApiResponse(event as Object)
    result = event.GetData()
    handleApiResponse(result)
end sub

sub handleApiResponse(result as Object)
    m.watchdog.control = "stop"
    m.requestBusy = false
    m.currentTask = invalid
    if result = invalid then return
    req = result.request
    if req = invalid then return

    if req.action = "loadWeather" then
        onWeatherLoaded(result)
    else if req.action = "createPairing" then
        onPairingCreated(result)
    else if req.action = "checkPairing" then
        onPairingChecked(result)
    else if req.action = "loadStore" then
        onStoreLoaded(result)
    else if req.action = "loadSettings" then
        onSettingsLoaded(result)
    else if req.action = "loadProducts" then
        onProductsLoaded(result)
    else if req.action = "loadCards" then
        onCardsLoaded(result)
    else if req.action = "loadCustomItems" then
        onCustomItemsLoaded(result)
    else if req.action = "loadAssignedPlaylist" then
        onAssignedPlaylistLoaded(result)
    else if req.action = "loadPlaylistRows" then
        onPlaylistRowsLoaded(result)
    else if req.action = "loadPlaylistMedia" then
        onPlaylistMediaLoaded(result)
    else if req.action = "verifyLicense" then
        onLicenseChecked(result)
    else if req.action = "loadOrders" then
        onOrdersLoaded(result)
    end if
end sub

sub onPairingCreated(result as Object)
    data = result.data
    if result.code < 200 or result.code >= 300 or Type(data) <> "roAssociativeArray" or data.terminal_id = invalid or data.code = invalid or data.device_token = invalid then
        m.canRetry = true
        m.stageTitle.text = "Não foi possível gerar o código"
        detail = "BUILD 17 • confira o Wi-Fi e pressione OK para tentar de novo."
        if result.error <> invalid and result.error <> "" then detail = "BUILD 17 • " + result.error
        if result.code > 0 then detail = detail + " (HTTP " + StrI(result.code) + ")"
        m.status.text = detail
        return
    end if
    m.terminalId = data.terminal_id
    m.deviceToken = data.device_token
    m.registry.Write("terminal_id", m.terminalId)
    m.registry.Write("device_token", m.deviceToken)
    m.registry.Flush()
    code = data.code
    if Len(code) = 8 then code = Left(code, 4) + "  " + Right(code, 4)
    m.pairCode.text = code
    m.pending = true
    m.stageTitle.text = "Digite este código no ADM da loja"
    m.stageBody.text = "No ADM: TV / Totem → Vincular TV → digite o código de 8 dígitos."
    m.status.text = "Aguardando confirmação do administrador. O código expira em até 5 minutos."
    m.pairTimer.control = "start"
end sub

sub onPairTimer(event as Object)
    if not m.pending or m.requestBusy then return
    m.pollCount = m.pollCount + 1
    if m.pollCount >= 118 then
        m.pending = false
        m.pairTimer.control = "stop"
        m.canRetry = true
        m.pairCode.text = "EXPIRADO"
        m.stageTitle.text = "O código expirou"
        m.stageBody.text = "Gere um código novo e confirme no ADM dentro de cinco minutos."
        m.status.text = "Nenhuma licença foi reservada por este código."
        return
    end if
    requestApi("POST", "rpc/get_roku_tv_terminal_content", { p_terminal_id: m.terminalId, p_device_token: m.deviceToken }, "checkPairing")
end sub

sub onPairingChecked(result as Object)
    if result.code < 200 or result.code >= 300 then
        m.status.text = "Sem conexão agora; vou tentar novamente."
        return
    end if
    data = firstRow(result.data)
    if data = invalid or Type(data) <> "roAssociativeArray" or data.store_slug = invalid or data.store_slug = "" then return
    activateAuthorizedTerminal(data)
end sub

sub activateAuthorizedTerminal(data as Object)
    m.resumeCheck = false
    m.pending = false
    m.paired = true
    m.pairTimer.control = "stop"
    m.pairCode.visible = false
    m.stageTitle.text = "Tela Roku vinculada"
    m.stageBody.text = "Carregando programação autorizada da loja…"
    m.status.text = "Vínculo e licença confirmados pelo servidor."
    m.description.text = "Tio Batata TV Roku  •  " + data.store_slug
    m.storeId = data.store_id
    m.storeSlug = data.store_slug
    m.terminalPlaylistId = ""
    if data.playlist_id <> invalid and data.playlist_id <> "" then m.terminalPlaylistId = data.playlist_id
    m.licenseTimer.control = "start"
    if m.storeId <> invalid and m.storeId <> "" then
        requestApi("GET", "stores?select=id,name,slug,logo_path,promo_text,is_published&id=eq." + m.storeId + "&is_published=eq.true", invalid, "loadStore")
    else
        m.status.text = "Servidor confirmou o vínculo, mas não retornou o ID da loja."
    end if
end sub

function firstRow(data)
    if data = invalid then return invalid
    if Type(data) = "roArray" then
        if data.Count() = 0 then return invalid
        return data[0]
    end if
    return data
end function

sub onStoreLoaded(result as Object)
    data = firstRow(result.data)
    if result.code < 200 or result.code >= 300 or data = invalid or Type(data) <> "roAssociativeArray" then
        m.status.text = "A loja está vinculada, mas não consegui carregar seus dados."
        return
    end if
    m.store = data
    m.storeId = data.id
    m.title.text = data.name
    if data.logo_path <> invalid and data.logo_path <> "" then m.brand.uri = data.logo_path
    if data.promo_text <> invalid and data.promo_text <> "" then m.description.text = data.promo_text
    path = "store_tv_settings?select=content_source,show_promotions,show_partners,show_products,show_product_prices,show_product_descriptions,show_order_notifications,show_weather,show_clock,latitude,longitude,store_city,product_seconds,promotion_seconds,partner_seconds&store_id=eq." + m.storeId
    requestApi("GET", path, invalid, "loadSettings")
end sub

sub onSettingsLoaded(result as Object)
    if result.code < 200 or result.code >= 300 then
        m.status.text = "Não consegui ler as opções de programação da TV."
        return
    end if
    m.settings = firstRow(result.data)
    if m.settings = invalid then m.settings = {}
    m.source = "storefront"
    if m.settings.content_source <> invalid then m.source = m.settings.content_source
    if m.terminalPlaylistId <> "" then
        path = "store_tv_playlists?select=id,name,is_active,rotation_mode&store_id=eq." + m.storeId + "&id=eq." + m.terminalPlaylistId + "&is_active=eq.true"
        requestApi("GET", path, invalid, "loadAssignedPlaylist")
    else
        m.playlistRandom = false
        loadProductsForStore()
    end if
end sub

sub loadProductsForStore()
    path = "products?select=id,name,description,weight_label,price,image_path,is_available,sort_order&store_id=eq." + m.storeId + "&is_available=eq.true&order=sort_order.asc"
    requestApi("GET", path, invalid, "loadProducts")
end sub

sub onAssignedPlaylistLoaded(result as Object)
    playlist = firstRow(result.data)
    if result.code < 200 or result.code >= 300 or playlist = invalid or Type(playlist) <> "roAssociativeArray" then
        m.status.text = "A playlist atribuída não está disponível."
        return
    end if
    m.assignedPlaylistName = playlist.name
    m.playlistRandom = playlist.rotation_mode = "random"
    path = "store_tv_playlist_media?select=id,media_id,display_seconds,sort_order,play_mode,starts_on,ends_on,weekday_mask,time_start,time_end&playlist_id=eq." + m.terminalPlaylistId + "&order=sort_order.asc"
    requestApi("GET", path, invalid, "loadPlaylistRows")
end sub

function dateKey(dt as Object) as String
    yearText = StrI(dt.GetYear())
    monthText = StrI(dt.GetMonth())
    dayText = StrI(dt.GetDayOfMonth())
    if Len(monthText) < 2 then monthText = "0" + monthText
    if Len(dayText) < 2 then dayText = "0" + dayText
    return yearText + "-" + monthText + "-" + dayText
end function

function weekdayAllowed(maskValue, weekday as Integer) as Boolean
    if maskValue = invalid then return true
    mask = Int(maskValue)
    if mask < 1 then return false
    bitIndex = weekday - 1
    if weekday = 0 then bitIndex = 6
    bitValue = Int(2 ^ bitIndex)
    return (Int(mask / bitValue) mod 2) = 1
end function

function scheduleMinute(value as String) as Integer
    if Len(value) < 5 then return -1
    return Val(Left(value, 2)) * 60 + Val(Mid(value, 4, 2))
end function

function playlistItemAvailableNow(item as Object) as Boolean
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    today = dateKey(dt)
    if item.starts_on <> invalid and item.starts_on <> "" and today < item.starts_on then return false
    if item.ends_on <> invalid and item.ends_on <> "" and today > item.ends_on then return false
    if item.weekday_mask <> invalid and not weekdayAllowed(item.weekday_mask, dt.GetDayOfWeek()) then return false
    startText = ""
    endText = ""
    if item.time_start <> invalid then startText = item.time_start
    if item.time_end <> invalid then endText = item.time_end
    if startText <> "" and endText <> "" then
        nowMinute = dt.GetHours() * 60 + dt.GetMinutes()
        startMinute = scheduleMinute(startText)
        endMinute = scheduleMinute(endText)
        if startMinute < 0 or endMinute < 0 then return false
        if startMinute <= endMinute then
            if nowMinute < startMinute or nowMinute > endMinute then return false
        else
            if nowMinute < startMinute and nowMinute > endMinute then return false
        end if
    end if
    return true
end function

sub onPlaylistRowsLoaded(result as Object)
    m.playlistRows = []
    m.hasScheduleRules = false
    if result.code >= 200 and result.code < 300 and Type(result.data) = "roArray" then
        for each scheduleRow in result.data
            if scheduleRow.starts_on <> invalid and scheduleRow.starts_on <> "" then m.hasScheduleRules = true
            if scheduleRow.ends_on <> invalid and scheduleRow.ends_on <> "" then m.hasScheduleRules = true
            if scheduleRow.weekday_mask <> invalid and Int(scheduleRow.weekday_mask) <> 127 then m.hasScheduleRules = true
            if scheduleRow.time_start <> invalid and scheduleRow.time_start <> "" then m.hasScheduleRules = true
            if playlistItemAvailableNow(scheduleRow) then m.playlistRows.Push(scheduleRow)
        end for
    end if
    if m.playlistRows.Count() = 0 then
        m.items = []
        beginPlayback()
        return
    end if
    ids = []
    for each row in m.playlistRows
        if row.media_id <> invalid then ids.Push(row.media_id)
    end for
    if ids.Count() = 0 then
        m.items = []
        beginPlayback()
        return
    end if
    filterValue = "in."
    filterValue = filterValue + "("
    for i = 0 to ids.Count() - 1
        if i > 0 then filterValue = filterValue + ","
        filterValue = filterValue + ids[i]
    end for
    filterValue = filterValue + ")"
    path = "store_tv_media?select=id,title,media_type,source_type,media_url&store_id=eq." + m.storeId + "&id=" + filterValue
    requestApi("GET", path, invalid, "loadPlaylistMedia")
end sub

sub onPlaylistMediaLoaded(result as Object)
    mediaRows = []
    if result.code >= 200 and result.code < 300 and Type(result.data) = "roArray" then mediaRows = result.data
    m.items = []
    for each row in m.playlistRows
        media = findMedia(mediaRows, row.media_id)
        if media = invalid then continue for
        title = media.title
        image = ""
        video = ""
        if media.media_url <> invalid then
            if media.media_type = "image" then image = media.media_url
            if media.media_type = "video" then video = media.media_url
        end if
        label = "Biblioteca de mídias"
        if media.source_type = "youtube" then label = "YouTube — requer validação no Roku"
        playMode = "seconds"
        if row.play_mode <> invalid then playMode = row.play_mode
        addItem(title, "", image, video, label, itemSeconds(row.display_seconds, 15), playMode)
    end for
    m.pairCode.visible = false
    m.controls.text = "Playlist da TV: " + m.assignedPlaylistName
    beginPlayback()
end sub

function findMedia(rows as Object, mediaId)
    if rows = invalid or mediaId = invalid then return invalid
    for each media in rows
        if media.id = mediaId then return media
    end for
    return invalid
end function

sub onProductsLoaded(result as Object)
    if result.code >= 200 and result.code < 300 and Type(result.data) = "roArray" then
        m.products = result.data
    else
        m.products = []
    end if
    if m.source = "custom_playlist" then
        path = "store_tv_playlist_items?select=item_type,product_id,title,description,image_url,video_url,display_seconds,sort_order,is_active&store_id=eq." + m.storeId + "&is_active=eq.true&order=sort_order.asc"
        requestApi("GET", path, invalid, "loadCustomItems")
    else
        path = "storefront_cards?select=kind,title,description,image_path,video_url,display_seconds,sort_order,is_active&store_id=eq." + m.storeId + "&is_active=eq.true&order=sort_order.asc"
        requestApi("GET", path, invalid, "loadCards")
    end if
end sub

function settingEnabled(name as String, defaultValue as Boolean) as Boolean
    if m.settings = invalid then return defaultValue
    value = m.settings[name]
    if value = invalid then return defaultValue
    return value
end function

function itemSeconds(value, fallback as Integer) as Integer
    seconds = fallback
    if value <> invalid then seconds = Int(value)
    if seconds < 5 then seconds = 15
    if seconds > 300 then seconds = 300
    return seconds
end function

sub addItem(title as String, description as String, image as String, video as String, label as String, seconds as Integer, playMode as String)
    if title = "" then return
    m.items.Push({ title: title, description: description, image: image, video: video, label: label, seconds: seconds, playMode: playMode })
end sub

sub addProducts()
    if not settingEnabled("show_products", true) then return
    for each product in m.products
        desc = productDescription(product)
        image = ""
        if product.image_path <> invalid then image = product.image_path
        addItem(product.name, desc, image, "", "Cardápio", itemSeconds(m.settings.product_seconds, 15), "seconds")
    end for
end sub

function productDescription(product as Object) as String
    result = ""
    if settingEnabled("show_product_descriptions", true) then
        detail = ""
        if product.description <> invalid and product.description <> "" then detail = product.description
        if detail = "" and product.weight_label <> invalid then detail = product.weight_label
        if detail <> "" then result = detail
    end if
    if settingEnabled("show_product_prices", true) and product.price <> invalid then
        priceText = FormatJson(product.price)
        dot = Instr(1, priceText, ".")
        if dot > 0 then priceText = Left(priceText, dot - 1) + "," + Mid(priceText, dot + 1)
        if result <> "" then result = result + " • "
        result = result + "R$ " + priceText
    end if
    return result
end function

sub onCardsLoaded(result as Object)
    m.items = []
    if result.code >= 200 and result.code < 300 and Type(result.data) = "roArray" then
        for each card in result.data
            kind = ""
            if card.kind <> invalid then kind = card.kind
            label = "Conteúdo"
            if kind = "promotion" then
                if not settingEnabled("show_promotions", true) then continue for
                label = "Promoção"
                seconds = itemSeconds(m.settings.promotion_seconds, 15)
            else if kind = "partnership" then
                if not settingEnabled("show_partners", true) then continue for
                label = "Parceiro"
                seconds = itemSeconds(m.settings.partner_seconds, 15)
            else
                continue for
            end if
            image = ""
            video = ""
            desc = ""
            if card.image_path <> invalid then image = card.image_path
            if card.video_url <> invalid then video = card.video_url
            if card.description <> invalid then desc = card.description
            if card.display_seconds <> invalid then seconds = itemSeconds(card.display_seconds, seconds)
            addItem(card.title, desc, image, video, label, seconds, "seconds")
        end for
    end if
    addProducts()
    beginPlayback()
end sub

sub onCustomItemsLoaded(result as Object)
    m.items = []
    if result.code >= 200 and result.code < 300 and Type(result.data) = "roArray" then
        for each item in result.data
            if item.item_type = "weather" or item.item_type = "clock" or item.item_type = "catalog" or item.item_type = "lottery_results" then continue for
            if item.item_type = "custom" and item.title = "DEMONSTRAÇÃO INTERATIVA TV TIO BATATA" then continue for
            title = ""
            desc = ""
            image = ""
            video = ""
            label = "Conteúdo da TV"
            if item.title <> invalid then title = item.title
            if item.description <> invalid then desc = item.description
            if item.image_url <> invalid then image = item.image_url
            if item.video_url <> invalid then video = item.video_url
            seconds = itemSeconds(item.display_seconds, 15)
            if item.item_type = "product" and item.product_id <> invalid then
                product = findProduct(item.product_id)
                if product <> invalid then
                    title = product.name
                    desc = productDescription(product)
                    if product.image_path <> invalid then image = product.image_path
                    label = "Cardápio"
                end if
            end if
            addItem(title, desc, image, video, label, seconds, "seconds")
        end for
    end if
    beginPlayback()
end sub

function findProduct(productId)
    if m.products = invalid then return invalid
    for each product in m.products
        if product.id = productId then return product
    end for
    return invalid
end function

sub beginPlayback()
    m.stageBody.translation = [775, 242]
    m.slideIndex = 0
    rebuildPlayOrder()
    m.slidesSinceOrders = 0
    m.slideImage.visible = false
    m.slideVideo.visible = false
    m.pairCode.visible = false
    m.stageTitle.text = ""
    m.ordersCard.visible = false
    m.ordersTitle.visible = false
    m.ordersBody.visible = false
    m.ordersTitle.text = "PEDIDOS ATUALIZADOS"
    m.ordersBody.text = ""
    m.status.visible = false
    m.controls.visible = false
    clockEnabled = settingEnabled("show_clock", true)
    weatherEnabled = settingEnabled("show_weather", false)
    m.clock.visible = clockEnabled
    m.clockDate.visible = clockEnabled
    m.clockTimer.control = "start"
    updateLayoutClock()
    if weatherEnabled and m.settings.latitude <> invalid and m.settings.longitude <> invalid then
        m.weather.visible = true
        m.weatherTimer.control = "start"
        requestStoreWeather()
    else
        m.weather.visible = false
        m.weatherTimer.control = "stop"
    end if
    if settingEnabled("show_order_notifications", false) then
        m.orderTimer.control = "start"
    else
        m.orderTimer.control = "stop"
    end if
    if m.items.Count() = 0 then
        m.stageTitle.text = "Nenhum conteúdo ativo"
        m.stageBody.text = "Cadastre conteúdos para a programação desta loja no ADM."
        m.status.text = "Aguardando atualização da programação."
    else
        showSlide()
    end if
    if settingEnabled("show_order_notifications", false) and m.storeSlug <> invalid and m.storeSlug <> "" then
        requestApi("POST", "rpc/get_roku_tv_order_notifications", { p_terminal_id: m.terminalId, p_device_token: m.deviceToken }, "loadOrders")
    end if
end sub

sub updateLayoutClock()
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    m.clock.text = dt.asTimeStringLoc("short-h24")
    m.clockDate.text = dt.AsDateString("short-weekday")
end sub

sub onLayoutClockTimer(event as Object)
    if m.settings <> invalid and settingEnabled("show_clock", true) then updateLayoutClock()
end sub

sub requestStoreWeather()
    if m.settings = invalid or m.settings.latitude = invalid or m.settings.longitude = invalid then return
    lat = FormatJson(m.settings.latitude)
    lon = FormatJson(m.settings.longitude)
    url = "https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon + "&current=temperature_2m&timezone=auto"
    if not m.requestBusy then requestApi("GET", url, invalid, "loadWeather")
end sub

sub onLayoutWeatherTimer(event as Object)
    if m.settings <> invalid and settingEnabled("show_weather", false) and not m.requestBusy then requestStoreWeather()
end sub

sub onWeatherLoaded(result as Object)
    if result.code < 200 or result.code >= 300 or result.data = invalid or result.data.current = invalid or result.data.current.temperature_2m = invalid then
        return
    end if
    temperature = Int(result.data.current.temperature_2m)
    city = ""
    if m.settings.store_city <> invalid then city = m.settings.store_city
    if city = "" then city = "Agora"
    temperatureText = StrI(temperature)
    if Left(temperatureText, 1) = " " then temperatureText = Mid(temperatureText, 2)
    m.weather.text = temperatureText + "°C  •  " + city
    m.weather.visible = true
end sub

sub onOrderTimer(event as Object)
    if not m.paired or m.requestBusy or m.storeSlug = invalid or not settingEnabled("show_order_notifications", false) then return
    requestApi("POST", "rpc/get_roku_tv_order_notifications", { p_terminal_id: m.terminalId, p_device_token: m.deviceToken }, "loadOrders")
end sub

sub onOrdersLoaded(result as Object)
    if result.code < 200 or result.code >= 300 then return
    previousSignature = m.ordersSignature
    if Type(result.data) = "roArray" then
        m.orders = result.data
    else
        m.orders = []
    end if
    m.ordersSignature = ordersSignature(m.orders)
    if m.ordersSignature <> previousSignature then
        if m.orders.Count() > 0 then
            m.orderPage = 0
            showOrderPage()
        else if m.showingOrders then
            m.showingOrders = false
            showSlide()
        end if
    end if
end sub

function ordersSignature(orders as Object) as String
    signature = ""
    if Type(orders) <> "roArray" then return signature
    for each order in orders
        signature = signature + scalarText(order.order_number) + "|" + scalarText(order.status) + "|" + scalarText(order.updated_at) + "|" + scalarText(order.table_number) + "|" + scalarText(order.first_name) + "|" + scalarText(order.waiter_name) + "|"
        if order.items <> invalid then signature = signature + FormatJson(order.items)
        signature = signature + Chr(30)
    end for
    return signature
end function

function firstName(value) as String
    if value = invalid then return ""
    text = value
    spaceAt = Instr(1, text, " ")
    if spaceAt > 0 then text = Left(text, spaceAt - 1)
    return text
end function

function scalarText(value) as String
    if value = invalid then return ""
    if Type(value) = "String" then return value
    return FormatJson(value)
end function

function orderLine(order as Object) as String
    status = "EM PREPARO"
    if order.status = "ready" then status = "PRONTO"
    line = "#" + StrI(Int(order.order_number)) + "  " + status
    if order.table_number <> invalid and order.table_number <> "" then line = line + "  • Mesa " + scalarText(order.table_number)
    if order.first_name <> invalid then
        name = firstName(order.first_name)
        if name <> "" then line = line + "  • " + name
    end if
    if order.waiter_name <> invalid then
        waiter = firstName(order.waiter_name)
        if waiter <> "" then line = line + "  • Garçom " + waiter
    end if
    itemsText = ""
    if Type(order.items) = "roArray" then
        itemCount = order.items.Count()
        if itemCount > 3 then itemCount = 3
        for i = 0 to itemCount - 1
            item = order.items[i]
            if itemsText <> "" then itemsText = itemsText + ", "
            qty = "1"
            if item.quantity <> invalid then qty = scalarText(item.quantity)
            itemName = "Item"
            if item.name <> invalid then itemName = item.name
            unit = ""
            if item.quantity_unit <> invalid and item.quantity_unit <> "unit" then unit = " " + item.quantity_unit
            itemsText = itemsText + qty + unit + "x " + itemName
        end for
        if order.items.Count() > itemCount then itemsText = itemsText + "…"
    end if
    if itemsText <> "" then line = line + Chr(10) + itemsText
    return line
end function

sub showOrderPage()
    if not settingEnabled("show_order_notifications", false) or m.orders.Count() = 0 then return
    m.showingOrders = true
    m.slideTimer.control = "stop"
    m.slideVideo.control = "stop"
    m.slideVideo.visible = false
    m.slideImage.uri = ""
    if m.currentItemIndex >= 0 and m.currentItemIndex < m.items.Count() then
        currentItem = m.items[m.currentItemIndex]
        if currentItem.image <> "" then
            m.slideImage.uri = currentItem.image
        else
            m.slideImage.uri = "pkg:/images/tio-batata-logo.png"
        end if
    end if
    m.slideImage.visible = true
    m.stageTitle.visible = false
    m.stageBody.visible = false
    m.ordersCard.visible = true
    m.ordersTitle.visible = true
    m.ordersBody.visible = true
    pageCount = Int((m.orders.Count() + 4) / 5)
    if pageCount < 1 then pageCount = 1
    m.ordersTitle.text = "PEDIDOS ATUALIZADOS  " + StrI(m.orderPage + 1) + "/" + StrI(pageCount)
    board = ""
    first = m.orderPage * 5
    last = first + 4
    if last >= m.orders.Count() then last = m.orders.Count() - 1
    for i = first to last
        if board <> "" then board = board + Chr(10) + Chr(10)
        board = board + orderLine(m.orders[i])
    end for
    m.ordersBody.text = board
    m.slideTimer.duration = 10
    m.slideTimer.control = "start"
end sub

sub onOrderPageTimer()
    pageCount = Int((m.orders.Count() + 4) / 5)
    if m.orderPage + 1 < pageCount then
        m.orderPage = m.orderPage + 1
        showOrderPage()
    else
        m.showingOrders = false
        showSlide()
    end if
end sub

sub rebuildPlayOrder()
    m.playOrder = []
    for i = 0 to m.items.Count() - 1
        m.playOrder.Push(i)
    end for
    if m.playlistRandom then shufflePlayOrder()
end sub

sub shufflePlayOrder()
    if m.playOrder = invalid or m.playOrder.Count() < 2 then return
    for i = m.playOrder.Count() - 1 to 1 step -1
        j = Int(Rnd(i + 1)) - 1
        if j < 0 then j = 0
        temp = m.playOrder[i]
        m.playOrder[i] = m.playOrder[j]
        m.playOrder[j] = temp
    end for
    if m.playOrder.Count() > 1 and m.lastPlayedItemIndex >= 0 and m.playOrder[0] = m.lastPlayedItemIndex then
        temp = m.playOrder[0]
        m.playOrder[0] = m.playOrder[1]
        m.playOrder[1] = temp
    end if
end sub

sub advanceSlide()
    if m.items.Count() = 0 then return
    if m.playOrder = invalid or m.playOrder.Count() <> m.items.Count() then rebuildPlayOrder()
    m.slideIndex = m.slideIndex + 1
    if m.slideIndex >= m.playOrder.Count() then
        m.slideIndex = 0
        if m.playlistRandom then shufflePlayOrder()
    end if
    showSlide()
end sub

sub showSlide()
    if m.items.Count() = 0 then return
    if m.slideIndex >= m.items.Count() then m.slideIndex = 0
    itemIndex = m.slideIndex
    if m.playOrder <> invalid and m.playOrder.Count() = m.items.Count() then itemIndex = m.playOrder[m.slideIndex]
    m.currentItemIndex = itemIndex
    m.lastPlayedItemIndex = itemIndex
    item = m.items[itemIndex]
    m.stageTitle.text = item.title
    m.stageBody.text = item.description
    m.pairCode.visible = false
    m.slideImage.uri = ""
    m.slideImage.visible = false
    m.slideVideo.control = "stop"
    m.slideVideo.visible = false
    videoUntilEnd = false
    if item.video <> "" and isDirectVideo(item.video) then
        content = CreateObject("roSGNode", "ContentNode")
        content.url = item.video
        content.title = item.title
        content.streamFormat = videoFormat(item.video)
        m.slideVideo.content = content
        m.slideVideo.visible = true
        m.slideVideo.control = "play"
        videoUntilEnd = item.playMode = "until_end"
    else if item.image <> "" then
        m.slideImage.uri = item.image
        m.slideImage.visible = true
    end if
    m.status.text = item.label
    m.status.visible = false
    m.stageTitle.visible = true
    m.stageBody.visible = true
    m.ordersCard.visible = false
    m.ordersTitle.visible = false
    m.ordersBody.visible = false
    m.showingOrders = false
    m.controls.visible = false
    if videoUntilEnd then
        m.slideTimer.control = "stop"
    else
        m.slideTimer.duration = item.seconds
        m.slideTimer.control = "start"
    end if
end sub

function isDirectVideo(url as String) as Boolean
    lowered = LCase(url)
    if Instr(1, lowered, "youtube.com") > 0 or Instr(1, lowered, "youtu.be") > 0 then return false
    return Instr(1, lowered, ".mp4") > 0 or Instr(1, lowered, ".m3u8") > 0 or Instr(1, lowered, ".webm") > 0
end function

function videoFormat(url as String) as String
    lowered = LCase(url)
    if Instr(1, lowered, ".m3u8") > 0 then return "hls"
    if Instr(1, lowered, ".webm") > 0 then return "webm"
    return "mp4"
end function

sub onSlideTimer(event as Object)
    if not m.paired then return
    if m.showingOrders then
        onOrderPageTimer()
        return
    end if
    if m.items.Count() > 0 then
        m.slideVideo.control = "stop"
        advanceSlide()
    end if
end sub

sub onVideoState(event as Object)
    videoState = event.GetData()
    if (videoState = "finished" or videoState = "error") and m.items.Count() > 0 and not m.showingOrders then
        m.slideTimer.control = "stop"
        advanceSlide()
    end if
end sub

sub onLicenseTimer(event as Object)
    if m.paired and not m.requestBusy then
        if m.terminalPlaylistId <> "" and m.hasScheduleRules then m.forcePlaylistReload = true
        requestApi("POST", "rpc/get_roku_tv_terminal_content", { p_terminal_id: m.terminalId, p_device_token: m.deviceToken }, "verifyLicense")
    end if
end sub

sub onLicenseChecked(result as Object)
    data = firstRow(result.data)
    if result.code < 200 or result.code >= 300 then
        m.slideTimer.control = "stop"
        m.slideVideo.control = "stop"
        m.slideVideo.visible = false
        m.slideImage.visible = false
        m.orderTimer.control = "stop"
        m.showingOrders = false
        m.licensePaused = true
        m.stageTitle.text = "Verificando a autorização da TV Roku"
        m.stageBody.text = "A programação foi pausada até o servidor confirmar novamente o vínculo e a licença."
        m.status.text = "Reconectando com credencial segura do Roku…"
        if m.resumeCheck then
            m.paired = true
            m.licenseTimer.control = "start"
        end if
        return
    end if
    if data = invalid or Type(data) <> "roAssociativeArray" or data.store_slug = invalid then
        if m.resumeCheck then
            m.resumeCheck = false
            m.registry.Delete("terminal_id")
            m.registry.Delete("device_token")
            m.registry.Flush()
            m.canRetry = false
            m.stageTitle.text = "Renovando o vínculo deste Roku"
            m.stageBody.translation = [775, 365]
            m.stageBody.text = "O vínculo antigo foi desativado. Gerando um novo código seguro para usar a licença liberada."
            m.status.text = "Solicitando um novo pareamento; nenhuma outra TV será alterada."
            createPairingRequest()
            return
        end if
        m.paired = false
        m.licenseTimer.control = "stop"
        m.orderTimer.control = "stop"
        m.slideTimer.control = "stop"
        m.slideVideo.control = "stop"
        m.slideVideo.visible = false
        m.slideImage.visible = false
        m.stageTitle.text = "Vínculo da TV Roku indisponível"
        m.stageBody.text = "A licença não está ativa. Pressione OK para novo pareamento após conferir no ADM."
        m.status.text = "A programação foi pausada por segurança."
        m.canRetry = true
        return
    end if
    if m.resumeCheck then
        activateAuthorizedTerminal(data)
        return
    end if
    newPlaylistId = ""
    if data.playlist_id <> invalid then newPlaylistId = data.playlist_id
    changedPlaylist = newPlaylistId <> m.terminalPlaylistId
    m.terminalPlaylistId = newPlaylistId
    if m.licensePaused or changedPlaylist or m.forcePlaylistReload then
        m.licensePaused = false
        m.forcePlaylistReload = false
        path = "store_tv_settings?select=content_source,show_promotions,show_partners,show_products,show_product_prices,show_product_descriptions,show_order_notifications,show_weather,show_clock,latitude,longitude,store_city,product_seconds,promotion_seconds,partner_seconds&store_id=eq." + m.storeId
        requestApi("GET", path, invalid, "loadSettings")
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "OK" and m.canRetry and not m.requestBusy then
        createPairingRequest()
        return true
    else if key = "right" and m.paired and m.items.Count() > 0 then
        m.showingOrders = false
        m.slideTimer.control = "stop"
        m.slideIndex = m.slideIndex + 1
        showSlide()
        return true
    else if key = "left" and m.paired and m.items.Count() > 0 then
        m.showingOrders = false
        m.slideTimer.control = "stop"
        m.slideIndex = m.slideIndex - 1
        if m.slideIndex < 0 then m.slideIndex = m.items.Count() - 1
        showSlide()
        return true
    end if
    return false
end function
