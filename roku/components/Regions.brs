' Languages and countries: worked out from the way each playlist names its categories
' ("US | News", "|FR| Cinema", "[DE] Sport", "SPANISH MOVIES"), so the list to pick from is
' whatever turns up in the viewer's own playlist. Same rules as lib/core/regions.dart.

function regionWords() as object
    t = {}
    t["english"] = "English"
    t["spanish"] = "Spanish"
    t["espanol"] = "Spanish"
    t["español"] = "Spanish"
    t["french"] = "French"
    t["francais"] = "French"
    t["français"] = "French"
    t["france"] = "French"
    t["german"] = "German"
    t["germany"] = "German"
    t["deutsch"] = "German"
    t["deutschland"] = "German"
    t["italian"] = "Italian"
    t["italy"] = "Italian"
    t["italia"] = "Italian"
    t["portuguese"] = "Portuguese"
    t["portugal"] = "Portuguese"
    t["brazil"] = "Brazil"
    t["brasil"] = "Brazil"
    t["dutch"] = "Dutch"
    t["netherlands"] = "Dutch"
    t["nederland"] = "Dutch"
    t["arabic"] = "Arabic"
    t["arab"] = "Arabic"
    t["turkish"] = "Turkish"
    t["turkey"] = "Turkish"
    t["turkiye"] = "Turkish"
    t["polish"] = "Polish"
    t["poland"] = "Polish"
    t["romanian"] = "Romanian"
    t["romania"] = "Romanian"
    t["russian"] = "Russian"
    t["russia"] = "Russian"
    t["ukraine"] = "Ukraine"
    t["ukrainian"] = "Ukraine"
    t["greek"] = "Greek"
    t["greece"] = "Greek"
    t["albanian"] = "Albanian"
    t["albania"] = "Albanian"
    t["bulgarian"] = "Bulgarian"
    t["bulgaria"] = "Bulgarian"
    t["hungarian"] = "Hungarian"
    t["hungary"] = "Hungarian"
    t["czech"] = "Czech"
    t["slovakia"] = "Slovak"
    t["croatia"] = "Croatian"
    t["serbia"] = "Serbian"
    t["swedish"] = "Swedish"
    t["sweden"] = "Swedish"
    t["norwegian"] = "Norwegian"
    t["norway"] = "Norwegian"
    t["danish"] = "Danish"
    t["denmark"] = "Danish"
    t["finnish"] = "Finnish"
    t["finland"] = "Finnish"
    t["belgium"] = "Belgium"
    t["switzerland"] = "Switzerland"
    t["austria"] = "Austria"
    t["ireland"] = "Ireland"
    t["canada"] = "Canada"
    t["australia"] = "Australia"
    t["usa"] = "United States"
    t["mexico"] = "Mexico"
    t["argentina"] = "Argentina"
    t["colombia"] = "Colombia"
    t["chile"] = "Chile"
    t["peru"] = "Peru"
    t["latino"] = "Latin America"
    t["latin"] = "Latin America"
    t["latam"] = "Latin America"
    t["hindi"] = "India"
    t["india"] = "India"
    t["indian"] = "India"
    t["tamil"] = "Tamil"
    t["telugu"] = "Telugu"
    t["punjabi"] = "Punjabi"
    t["malayalam"] = "Malayalam"
    t["bangla"] = "Bangla"
    t["bengali"] = "Bangla"
    t["pakistan"] = "Pakistan"
    t["pakistani"] = "Pakistan"
    t["urdu"] = "Pakistan"
    t["afghanistan"] = "Afghanistan"
    t["persian"] = "Persian"
    t["farsi"] = "Persian"
    t["iran"] = "Persian"
    t["kurdish"] = "Kurdish"
    t["kurd"] = "Kurdish"
    t["hebrew"] = "Hebrew"
    t["israel"] = "Hebrew"
    t["armenia"] = "Armenian"
    t["armenian"] = "Armenian"
    t["chinese"] = "Chinese"
    t["china"] = "Chinese"
    t["japanese"] = "Japanese"
    t["japan"] = "Japanese"
    t["korean"] = "Korean"
    t["korea"] = "Korean"
    t["filipino"] = "Filipino"
    t["philippines"] = "Filipino"
    t["thai"] = "Thai"
    t["thailand"] = "Thai"
    t["vietnam"] = "Vietnamese"
    t["vietnamese"] = "Vietnamese"
    t["indonesia"] = "Indonesian"
    t["malaysia"] = "Malaysian"
    t["africa"] = "Africa"
    t["african"] = "Africa"
    return t
end function

function regionCodes() as object
    t = {}
    t["en"] = "English"
    t["eng"] = "English"
    t["us"] = "United States"
    t["uk"] = "United Kingdom"
    t["gb"] = "United Kingdom"
    t["ca"] = "Canada"
    t["can"] = "Canada"
    t["au"] = "Australia"
    t["aus"] = "Australia"
    t["nz"] = "New Zealand"
    t["ie"] = "Ireland"
    t["es"] = "Spain"
    t["esp"] = "Spain"
    t["spa"] = "Spanish"
    t["mx"] = "Mexico"
    t["mex"] = "Mexico"
    t["lat"] = "Latin America"
    t["fr"] = "French"
    t["fra"] = "French"
    t["de"] = "German"
    t["ger"] = "German"
    t["deu"] = "German"
    t["it"] = "Italian"
    t["ita"] = "Italian"
    t["pt"] = "Portuguese"
    t["por"] = "Portuguese"
    t["br"] = "Brazil"
    t["bra"] = "Brazil"
    t["nl"] = "Dutch"
    t["ned"] = "Dutch"
    t["be"] = "Belgium"
    t["ch"] = "Switzerland"
    t["at"] = "Austria"
    t["se"] = "Swedish"
    t["swe"] = "Swedish"
    t["no"] = "Norwegian"
    t["nor"] = "Norwegian"
    t["dk"] = "Danish"
    t["den"] = "Danish"
    t["fi"] = "Finnish"
    t["fin"] = "Finnish"
    t["pl"] = "Polish"
    t["pol"] = "Polish"
    t["ro"] = "Romanian"
    t["rou"] = "Romanian"
    t["ru"] = "Russian"
    t["rus"] = "Russian"
    t["ua"] = "Ukraine"
    t["tr"] = "Turkish"
    t["tur"] = "Turkish"
    t["gr"] = "Greek"
    t["gre"] = "Greek"
    t["al"] = "Albanian"
    t["alb"] = "Albanian"
    t["bg"] = "Bulgarian"
    t["hu"] = "Hungarian"
    t["cz"] = "Czech"
    t["sk"] = "Slovak"
    t["hr"] = "Croatian"
    t["rs"] = "Serbian"
    t["srb"] = "Serbian"
    t["si"] = "Slovenian"
    t["mk"] = "Macedonian"
    t["yu"] = "Ex-Yugoslavia"
    t["exyu"] = "Ex-Yugoslavia"
    t["ex"] = "Ex-Yugoslavia"
    t["ar"] = "Arabic"
    t["ara"] = "Arabic"
    t["arg"] = "Argentina"
    t["in"] = "India"
    t["ind"] = "India"
    t["pk"] = "Pakistan"
    t["pak"] = "Pakistan"
    t["bd"] = "Bangla"
    t["af"] = "Afghanistan"
    t["ir"] = "Persian"
    t["il"] = "Hebrew"
    t["cn"] = "Chinese"
    t["jp"] = "Japanese"
    t["kr"] = "Korean"
    t["ph"] = "Filipino"
    t["th"] = "Thai"
    t["vn"] = "Vietnamese"
    t["za"] = "South Africa"
    return t
end function

function regionRules() as object
    if m.rules <> invalid then return m.rules
    ambiguous = {}
    for each w in ["in", "it", "at", "be", "no", "ex", "can", "por", "den", "lat", "spa"]
        ambiguous[w] = true
    end for
    seps = "(?:\||:|\[|\]|\(|\)|\{|\}|┃|│|▎|▌|¦|•|»|«|–|—|-|_|/|★|☆|✦|◉|●)+"
    m.rules = {
        words: regionWords(),
        codes: regionCodes(),
        ambiguous: ambiguous,
        seps: CreateObject("roRegex", seps, ""),
        spaces: CreateObject("roRegex", "\s+", ""),
        letters: CreateObject("roRegex", "[\x00-\x40\x5B-\x60\x7B-\x7F]+", ""),
        known: {}
    }
    return m.rules
end function

function regionOfCategory(name as string) as string
    r = regionRules()
    found = r.known[name]
    if found = invalid then
        found = regionFromName(name, r)
        r.known[name] = found
    end if
    return found
end function

function regionFromName(name as string, r as object) as string
    parts = []
    for each p in r.seps.split(name)
        if p.trim() <> "" then parts.push(p.trim())
    end for
    if parts.count() = 0 then return "Other"
    prefixed = (parts.count() > 1 or r.seps.isMatch(name))
    for i = 0 to parts.count() - 1
        if i > 1 then exit for
        words = r.spaces.split(parts[i])
        first = LCase(words[0])
        code = r.codes[first]
        if code <> invalid then
            if words.count() = 1 and prefixed then return code
            ' "US NEWS": a code written in capitals at the very start.
            if i = 0 and words.count() > 1 and not r.ambiguous.doesExist(first) then
                if words[0] = UCase(words[0]) then return code
            end if
        end if
        word = r.words[first]
        if word <> invalid then return word
    end for
    for each w in r.letters.split(LCase(r.seps.replaceAll(name, " ")))
        if w <> "" then
            word = r.words[w]
            if word <> invalid then return word
        end if
    end for
    return "Other"
end function

' ---------- the viewer's choice (one per playlist; none saved means show everything) ----------
function regionKey() as string
    src = activeSource()
    if src = invalid then return "x"
    return src.name
end function

function keptRegions() as dynamic
    list = m.regions[regionKey()]
    if type(list) <> "roArray" or list.count() = 0 then return invalid
    keep = {}
    for each name in list
        keep[name] = true
    end for
    return keep
end function

function regionSummary() as string
    list = m.regions[regionKey()]
    if type(list) <> "roArray" or list.count() = 0 then return "All"
    if list.count() <= 2 then
        txt = list[0]
        if list.count() = 2 then txt = txt + ", " + list[1]
        return txt
    end if
    return list.count().toStr() + " selected"
end function

sub openRegions()
    if activeSource() = invalid then
        m.status.text = "Add a playlist first"
        return
    end if
    m.regionRows = []
    showList("Languages & countries", ["Reading your playlist..."], "regions", true)
    loadRegionCats()
end sub

sub loadRegionCats()
    actions = ["get_live_categories", "get_vod_categories", "get_series_categories"]
    for t = 0 to 2
        if m.catCache[t.toStr()] = invalid then
            m.regionType = t
            request(apiUrl(activeSource(), "&action=" + actions[t]), "lgcat")
            return
        end if
    end for
    buildRegionRows()
end sub

sub onRegionCats(data as dynamic)
    if m.mode <> "regions" or m.pane <> "list" then return
    if type(data) <> "roArray" then
        showSettings(true)
        m.status.text = "Could not read categories"
        return
    end if
    storeCats(m.regionType, data)
    loadRegionCats()
end sub

sub buildRegionRows()
    counts = {}
    for t = 0 to 2
        cache = m.catCache[t.toStr()]
        for i = 1 to cache.allN.count() - 1
            name = regionOfCategory(cache.allN[i])
            row = counts[name]
            if row = invalid then
                counts[name] = { name: name, n: 1, order: LCase(name) }
            else
                row.n = row.n + 1
            end if
        end for
    end for
    rows = []
    for each k in counts.keys()
        row = counts[k]
        if row.name = "Other" then row.order = "~"
        rows.push(row)
    end for
    rows.sortBy("order")
    keep = keptRegions()
    m.regionPick = {}
    for each row in rows
        if keep = invalid or keep.doesExist(row.name) then m.regionPick[row.name] = true
    end for
    m.regionRows = rows
    renderRegions(0)
end sub

sub renderRegions(at as integer)
    n = 0
    for each row in m.regionRows
        if m.regionPick.doesExist(row.name) then n = n + 1
    end for
    items = ["Save and show   (" + n.toStr() + " of " + m.regionRows.count().toStr() + " ticked)", "Tick all", "Untick all"]
    for each row in m.regionRows
        mark = "[   ]  "
        if m.regionPick.doesExist(row.name) then mark = "[ X ]  "
        items.push(mark + row.name + "   (" + row.n.toStr() + " categories)")
    end for
    m.list.content = makeContent(items)
    m.list.jumpToItem = at
end sub

sub regionAction(i as integer)
    if m.regionRows.count() = 0 then return
    if i = 0 then
        saveRegions()
        return
    else if i = 1 then
        for each row in m.regionRows
            m.regionPick[row.name] = true
        end for
    else if i = 2 then
        m.regionPick = {}
    else
        name = m.regionRows[i - 3].name
        if m.regionPick.doesExist(name) then
            m.regionPick.delete(name)
        else
            m.regionPick[name] = true
        end if
    end if
    renderRegions(i)
end sub

sub saveRegions()
    list = []
    for each row in m.regionRows
        if m.regionPick.doesExist(row.name) then list.push(row.name)
    end for
    if list.count() = 0 then
        m.status.text = "Tick at least one"
        return
    end if
    if list.count() = m.regionRows.count() then
        m.regions.delete(regionKey())
    else
        m.regions[regionKey()] = list
    end if
    saveExtras()
    for t = 0 to 2
        cache = m.catCache[t.toStr()]
        if cache <> invalid then
            applyHidden(cache, t)
            cache.last = 0
            if cache.names.count() > 1 then cache.last = 1
        end if
    end for
    m.recs = { movies: [], series: [], live: [] }
    m.recsLoaded = false
    m.recsBusy = false
    showSettings(true)
    m.list.jumpToItem = 1
    m.status.text = "Saved"
end sub
