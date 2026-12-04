' Searches the categories of one tab several at a time. Downloading, parsing and matching all
' happen here, off the screen thread, so the remote stays responsive while it runs.
sub init()
    m.top.functionName = "searchAll"
end sub

sub searchAll()
    t = m.top.kindIndex
    q = m.top.q
    limit = m.top.limit
    parallel = m.top.parallel
    actions = ["get_live_streams", "get_vod_streams", "get_series"]
    queue = []
    for each id in m.top.jobs
        queue.push({ id: id, tries: 0 })
    end for
    total = queue.count()
    ' A plain query can be looked for in the raw reply, so most categories never need parsing.
    quick = invalid
    if CreateObject("roRegex", "^[a-z0-9 ]+$", "").isMatch(q) then quick = CreateObject("roRegex", q, "i")
    port = CreateObject("roMessagePort")
    clock = CreateObject("roTimespan")
    lastSent = CreateObject("roTimespan")
    busy = {}
    hits = []
    sent = 0
    done = 0
    failed = 0
    next_ = 0
    while true
        while busy.count() < parallel and next_ < queue.count() and hits.count() < limit
            job = queue[next_]
            next_ = next_ + 1
            x = CreateObject("roUrlTransfer")
            x.setMessagePort(port)
            x.enableEncodings(true)
            x.retainBodyOnError(true)
            x.setUrl(m.top.base + "&action=" + actions[t] + "&category_id=" + job.id)
            if x.asyncGetToString() then
                busy[x.getIdentity().toStr()] = { x: x, job: job, at: clock.totalMilliseconds() }
            else
                done = done + 1
                failed = failed + 1
            end if
        end while
        if busy.count() = 0 or hits.count() >= limit then exit while
        msg = wait(250, port)
        retry = invalid
        if type(msg) = "roUrlEvent" then
            key = msg.getSourceIdentity().toStr()
            b = busy[key]
            if b <> invalid then
                busy.delete(key)
                ok = false
                if msg.getResponseCode() = 200 then ok = readReply(msg.getString(), t, q, quick, hits, limit)
                if ok then
                    done = done + 1
                else
                    retry = b.job
                end if
            end if
        else
            for each key in busy.keys()
                b = busy[key]
                if clock.totalMilliseconds() - b.at > 20000 then
                    b.x.asyncCancel()
                    busy.delete(key)
                    retry = b.job
                    exit for
                end if
            end for
        end if
        if retry <> invalid then
            ' Some providers refuse several connections at once: ask for fewer and try again.
            if parallel > 1 then parallel = parallel - 1
            retry.tries = retry.tries + 1
            if retry.tries < 3 then
                queue.push(retry)
            else
                done = done + 1
                failed = failed + 1
            end if
        end if
        if lastSent.totalMilliseconds() > 700 then
            m.top.progress = { done: done, total: total, hits: hits, failed: failed, finished: false }
            lastSent.mark()
        end if
    end while
    for each key in busy.keys()
        busy[key].x.asyncCancel()
    end for
    m.top.progress = { done: done, total: total, hits: hits, failed: failed, finished: true }
end sub

function readReply(body as string, t as integer, q as string, quick as dynamic, hits as object, limit as integer) as boolean
    if Left(body.trim(), 1) <> "[" then return false
    if quick <> invalid and not quick.isMatch(body) then return true
    data = ParseJson(body)
    if type(data) <> "roArray" then return false
    for each it in data
        if hits.count() >= limit then exit for
        nm = s(it.name)
        if Instr(1, LCase(nm), q) > 0 then hits.push(makeRec(t, it, nm))
    end for
    return true
end function
