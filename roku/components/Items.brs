' Shared by the screen and the search task.
function num(v as dynamic) as float
    t = type(v)
    if t = "roString" or t = "String" then return val(v)
    if t = "roInt" or t = "Integer" or t = "roInteger" or t = "LongInteger" or t = "roLongInteger" or t = "roFloat" or t = "Float" or t = "roDouble" or t = "Double" then return v
    return 0
end function

function goodUrl(u as dynamic) as string
    if type(u) = "roString" or type(u) = "String" then
        if Left(u, 4) = "http" then
            ' TMDB serves any size: ask for a small one so the Roku 3 doesn't load 600x900 posters
            if Instr(1, u, "image.tmdb.org/t/p/") > 0 then
                u = CreateObject("roRegex", "/t/p/[^/]+/", "").replace(u, "/t/p/w185/")
            end if
            return u
        end if
    end if
    return ""
end function

' best thumbnail the provider data offers
function pickPic(it as object) as string
    keys = ["stream_icon", "cover", "movie_image", "cover_big"]
    for each k in keys
        u = goodUrl(it[k])
        if u <> "" then return u
    end for
    bd = it.backdrop_path
    if type(bd) = "roArray" and bd.count() > 0 then return goodUrl(bd[0])
    return ""
end function

function s(v as dynamic) as string
    t = type(v)
    if t = "roString" or t = "String" then return v
    if t = "roInt" or t = "Integer" or t = "roInteger" or t = "LongInteger" or t = "roLongInteger" then return Str(v).trim()
    if t = "roFloat" or t = "Float" or t = "roDouble" or t = "Double" then return Str(Int(v)).trim()
    return ""
end function

' t: 0 live, 1 movies, 2 series
function makeRec(t as integer, it as object, nm as string) as object
    pic = pickPic(it)
    if t = 2 then return { kind: "series", name: nm, id: s(it.series_id), ext: "", pic: pic, added: num(it.last_modified), rating: num(it.rating) }
    if t = 0 then return { kind: "live", name: nm, id: s(it.stream_id), ext: "", pic: pic, added: num(it.added), rating: 0 }
    return { kind: "movie", name: nm, id: s(it.stream_id), ext: s(it.container_extension), pic: pic, added: num(it.added), rating: num(it.rating) }
end function
