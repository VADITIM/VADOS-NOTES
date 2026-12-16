import { create, field, linkButton, microLabel, pressable, segmented, setEnabled, slabButton } from "./components.js"
import { colorPanel, groupEndButton, sizeSlider, swatchButton, wheelButton } from "./controls.js"
import { folderLook, noteLook } from "./grid.js"
import { importFailureMessage, readPdf } from "./imports.js"
import { animate, curve, duration } from "./motion.js"
import { popTogether } from "./pill.js"
import * as preferences from "./preferences.js"
import { glyph, squircle, squircleRadius } from "./shapes.js"
import { fontFamily } from "./renderer.js"
import { installedFontFamilies, readToken } from "./storage.js"
import { syncSettings } from "./sync.js"
import { tokens } from "./tokens.js"
import { transferSheet } from "./transfer.js"

const asciiSliderLength = 220

function sheetPanel(heading, ...content) {
    const panel = create("div", "sheet-panel", microLabel(heading), ...content)
    squircle(panel, { radius: squircleRadius.sheet, fill: tokens.palette.panel_solid, border: tokens.palette.border_strong })
    return panel
}

function pickFile(accept) {
    return new Promise((resolve) => {
        const input = create("input")
        input.type = "file"
        input.accept = accept
        input.addEventListener("change", () => resolve(input.files?.[0] ?? null))
        input.addEventListener("cancel", () => resolve(null))
        input.click()
    })
}

function selectAllOnFocus(input) {
    input.addEventListener("focus", () => requestAnimationFrame(() => input.select()))
}

export function isFullScreen(request) {
    return request.kind === "settings" || request.kind === "transfer"
}

export function isNaming(request) {
    return ["newFolder", "renameFolder", "renameNote", "newNote", "pickGroup", "renameGroup"].includes(request.kind)
}

function nameSheet({ heading, initial, confirmTitle, confirmColor, selectsAll = false, confirm }) {
    const title = field({ placeholder: "Name", value: initial })
    const submit = () => {
        const trimmed = title.input.value.trim()
        if (trimmed) {
            confirm(trimmed)
        }
    }
    const button = slabButton(confirmTitle, confirmColor, submit)
    const refresh = () => setEnabled(button, title.input.value.trim().length > 0)
    title.input.addEventListener("input", refresh)
    title.input.addEventListener("keydown", (event) => {
        if (event.key === "Enter") {
            submit()
        }
    })
    if (selectsAll) {
        selectAllOnFocus(title.input)
    }
    refresh()
    const panel = sheetPanel(heading, title, button)
    panel.focusTarget = title.input
    return panel
}

function groupSheet(app, request) {
    const memberId = request.target.id
    const isFolders = request.target.kind === "folder"
    const groups = app.library.groups(request.parentId).filter((group) => group.isFolders === isFolders)
    const rows = create("div", "sheet-rows")
    for (const group of groups) {
        const row = create("button", "sheet-row", glyph("stack", { color: tokens.palette.accent, size: 18 }), create("span", "sheet-row-title", group.title), create("span", "sheet-row-spacer"), microLabel(String(group.members.length)))
        pressable(row)
        row.addEventListener("click", () => {
            app.library.addToGroup(memberId, group.id, request.parentId)
            app.navigator.show(null)
        })
        rows.append(row)
    }
    const title = field({ placeholder: "New group" })
    const create_ = () => {
        const trimmed = title.input.value.trim()
        if (!trimmed) {
            return
        }
        app.library.createGroup(trimmed, isFolders, memberId, request.parentId)
        app.navigator.show(null)
    }
    const button = slabButton("Create group", tokens.semantic.create, create_)
    title.input.addEventListener("input", () => setEnabled(button, title.input.value.trim().length > 0))
    title.input.addEventListener("keydown", (event) => {
        if (event.key === "Enter") {
            create_()
        }
    })
    setEnabled(button, false)
    const panel = sheetPanel("Add to group", ...(groups.length ? [rows] : []), title, button)
    panel.focusTarget = groups.length ? null : title.input
    return panel
}

function appearanceSheet(app, request) {
    const library = app.library
    const target = request.target
    const header = create("div", "appearance-header")
    const preview = create("span", "appearance-preview")
    const name = create("span", "appearance-name")
    header.append(preview, name)
    const swatches = create("div", "appearance-swatches")
    const wheelHost = create("div", "settings-panel-host")
    const icons = create("div", "appearance-icons")
    const wheelWriteDelay = 250
    let isWheelOpen = false
    let wheelColor = null
    let wheelTimer = null
    const details = () => {
        if (target.kind === "folder") {
            const notebook = library.notebook(target.id)
            return notebook ? { title: notebook.title, ...folderLook(notebook) } : null
        }
        const page = library.page(target.id)
        return page ? { title: library.noteTitle(page), ...noteLook(page) } : null
    }
    const apply = (changes) => {
        if (target.kind === "folder") {
            library.updateNotebook(target.id, changes)
        } else {
            library.updatePage(target.id, changes)
        }
        render()
    }
    const writeWheelColor = () => {
        clearTimeout(wheelTimer)
        wheelTimer = null
        if (wheelColor) {
            const color = wheelColor
            wheelColor = null
            apply({ color })
        }
    }
    const pickFromWheel = (hex) => {
        wheelColor = hex.toUpperCase()
        clearTimeout(wheelTimer)
        wheelTimer = setTimeout(writeWheelColor, wheelWriteDelay)
        render()
    }
    const wheel = wheelButton({ orientation: "horizontal", action: () => {
        isWheelOpen = !isWheelOpen
        if (isWheelOpen) {
            const panel = colorPanel({ color: shownColor() ?? tokens.folders.colors[0], onChange: pickFromWheel })
            wheelHost.replaceChildren(panel)
            popTogether(panel, true)
        } else {
            const panel = wheelHost.firstElementChild
            if (panel) {
                popTogether(panel, false).finished.then(() => panel.remove(), () => panel.remove())
            }
        }
        render()
    } })
    const plus = groupEndButton({ orientation: "horizontal", action: () => {
        const color = shownColor()
        if (color) {
            preferences.addFolderColorPreset(color)
            render()
        }
    } })
    const presetButtons = new Map()
    const shownColor = () => (wheelColor ?? details()?.color ?? null)?.toUpperCase() ?? null
    const iconButtons = tokens.folders.icons.map((icon) => {
        const button = create("button", "appearance-icon")
        pressable(button)
        button.addEventListener("click", () => apply({ icon }))
        icons.append(button)
        return { icon, button }
    })
    const render = () => {
        const current = details()
        if (!current) {
            return
        }
        const color = shownColor()
        preview.replaceChildren(glyph(current.icon, { color, size: 28 }))
        name.textContent = current.title
        const presets = preferences.folderColorPresets()
        for (const [preset, swatch] of presetButtons) {
            if (!presets.includes(preset)) {
                swatch.remove()
                presetButtons.delete(preset)
            }
        }
        const ordered = [wheel]
        for (const preset of presets) {
            let swatch = presetButtons.get(preset)
            if (!swatch) {
                swatch = swatchButton({ color: preset, orientation: "horizontal", onSelect: () => {
                    wheelColor = null
                    clearTimeout(wheelTimer)
                    apply({ color: preset })
                }, onRemove: () => {
                    preferences.removeFolderColorPreset(preset)
                    render()
                } })
                presetButtons.set(preset, swatch)
            }
            swatch.update({ color: preset, isSelected: preset.toUpperCase() === color })
            ordered.push(swatch)
        }
        ordered.push(plus)
        swatches.replaceChildren(...ordered)
        wheel.update({ isOpen: isWheelOpen })
        plus.update({ isEnabled: !presets.map((preset) => preset.toUpperCase()).includes(color) })
        for (const { icon, button } of iconButtons) {
            const isSelected = icon === current.icon
            button.replaceChildren(glyph(icon, { color: isSelected ? color : tokens.palette.text_muted }))
            button.style.borderColor = isSelected ? color : "transparent"
        }
    }
    render()
    const panel = sheetPanel("Icon & colour", header, swatches, wheelHost, icons, slabButton("Done", tokens.semantic.create, () => app.navigator.show(null)))
    panel.unsubscribe = writeWheelColor
    return panel
}

function moveSheet(app, request) {
    const library = app.library
    const target = request.target
    const tree = (parentId, depth) => library.folders(parentId).flatMap((folder) => [{ id: folder.id, notebook: folder, depth }, ...tree(folder.id, depth + 1)])
    const rows = target.kind === "folder" ? [{ id: "root", notebook: null, depth: 0 }, ...tree(null, 0)] : tree(null, 0)
    const list = create("div", "sheet-rows is-scrolling")
    for (const row of rows) {
        let isCurrent
        let isEnabled
        if (target.kind === "folder") {
            const destination = row.notebook?.id ?? null
            isCurrent = library.parentOf(target.id) === destination
            isEnabled = !isCurrent && library.canMoveNotebook(target.id, destination)
        } else {
            isCurrent = library.page(target.id)?.notebook === row.notebook?.id
            isEnabled = !isCurrent && Boolean(row.notebook)
        }
        const look = folderLook(row.notebook)
        const button = create("button", "sheet-row",
            glyph(row.notebook ? look.icon : "home", { color: row.notebook ? look.color : tokens.semantic.navigation, size: 18 }),
            create("span", "sheet-row-title", row.notebook?.title ?? "Folders (top level)"),
            create("span", "sheet-row-spacer"),
            isCurrent ? microLabel("Here") : null)
        button.style.paddingLeft = `${16 + row.depth * 22}px`
        setEnabled(button, isEnabled)
        pressable(button)
        button.addEventListener("click", () => {
            if (!isEnabled) {
                return
            }
            if (target.kind === "folder") {
                library.moveNotebook(target.id, row.notebook?.id ?? null)
            } else if (row.notebook) {
                library.movePage(target.id, row.notebook.id)
            }
            app.navigator.show(null)
        })
        list.append(button)
    }
    return sheetPanel("Move to", list)
}

function newNoteSheet(app, request) {
    const library = app.library
    const title = field({ placeholder: "Name", value: `Note ${library.pages(request.notebookId).length + 1}` })
    selectAllOnFocus(title.input)
    let isPdf = false
    let document_ = null
    const fileTitle = create("span", "pdf-choice-title", "Choose PDF")
    const fileDetail = microLabel("No file chosen")
    const choose = create("button", "pdf-choice", glyph("note_add", { color: tokens.semantic.import }), create("div", "pdf-choice-text", fileTitle, fileDetail))
    choose.hidden = true
    pressable(choose)
    const createButton = slabButton("Create", tokens.semantic.create, () => submit())
    const refresh = () => setEnabled(createButton, title.input.value.trim().length > 0 && (!isPdf || Boolean(document_)))
    const pick = async () => {
        const file = await pickFile("application/pdf,.pdf")
        if (!file) {
            return
        }
        fileTitle.textContent = file.name
        try {
            document_ = await readPdf(file)
            fileDetail.textContent = `${document_.pages.length} PAGE${document_.pages.length === 1 ? "" : "S"}`
            fileDetail.style.color = ""
            const trimmed = title.input.value.trim()
            if (!trimmed || trimmed.startsWith("Note ")) {
                title.input.value = file.name.replace(/\.pdf$/i, "")
            }
        } catch (error) {
            document_ = null
            fileDetail.textContent = importFailureMessage(error)
            fileDetail.style.color = tokens.semantic.destructive
        }
        refresh()
    }
    choose.addEventListener("click", pick)
    const kind = segmented([{ value: false, title: "Blank" }, { value: true, title: "PDF" }], false, (value) => {
        isPdf = value
        choose.hidden = !value
        if (value) {
            animate(choose, [{ opacity: 0 }, { opacity: 1 }], { milliseconds: duration("state"), curveName: "power_two_out" })
            if (!document_) {
                pick()
            }
        }
        refresh()
    })
    const submit = () => {
        const trimmed = title.input.value.trim()
        if (!trimmed || (isPdf && !document_)) {
            return
        }
        const page = library.createPage(request.notebookId, { title: trimmed, pdf: isPdf ? document_ : null })
        app.navigator.show(null)
        app.navigator.go({ kind: "page", notebookId: request.notebookId, pageId: page.id })
    }
    title.input.addEventListener("input", refresh)
    title.input.addEventListener("keydown", (event) => {
        if (event.key === "Enter") {
            submit()
        }
    })
    refresh()
    const panel = sheetPanel("New note", title, kind, choose, createButton)
    panel.focusTarget = title.input
    return panel
}

function settingsModule(label, detail, ...content) {
    const header = create("div", "settings-module-header", microLabel(label))
    if (detail !== null) {
        const detailLabel = microLabel(detail, tokens.palette.text_muted)
        header.append(detailLabel)
        header.detail = detailLabel
    }
    const module = create("div", "settings-module", header, ...content)
    module.header = header
    squircle(module, { radius: squircleRadius.panel, fill: tokens.palette.panel_solid, border: tokens.palette.border })
    return module
}

function settingsSlider(title, share, caption, onChange) {
    const value = create("span", "settings-slider-value", caption)
    const slider = sizeSlider({ share, length: 220, onChange: (next) => value.textContent = onChange(next) })
    return create("div", "settings-slider", slider, create("div", "settings-slider-text", microLabel(title, tokens.palette.text_muted), value))
}

function rangeShare(value, range) {
    return (value - range[0]) / (range[1] - range[0])
}

function rangeValue(share, range) {
    return range[0] + (range[1] - range[0]) * share
}

function fontDropdown() {
    const current = create("span", "font-dropdown-name")
    const caret = glyph("back", { color: tokens.palette.text_muted, size: 18 })
    caret.classList.add("font-dropdown-caret")
    const trigger = create("button", "font-dropdown-trigger", current, caret)
    squircle(trigger, { radius: squircleRadius.slot, fill: tokens.palette.sunken_deep, border: tokens.palette.border_control })
    pressable(trigger)
    const search = field({ placeholder: "Search fonts" })
    const list = create("div", "font-dropdown-list")
    const popover = create("div", "font-dropdown-popover", search, list)
    squircle(popover, { radius: squircleRadius.panel, fill: tokens.palette.panel_solid, border: tokens.palette.border_strong })
    popover.hidden = true
    const dropdown = create("div", "font-dropdown", trigger, popover)
    let installedFonts = []
    let isOpen = false
    const showCurrent = () => {
        current.textContent = preferences.writingFont()
        current.style.fontFamily = fontFamily(preferences.writingFont())
    }
    const renderList = () => {
        const query = search.input.value.trim().toLowerCase()
        const selected = preferences.writingFont()
        const names = [...tokens.text.fonts, ...installedFonts.filter((name) => !tokens.text.fonts.includes(name))]
        const shown = names.filter((name) => name.toLowerCase().includes(query))
        list.replaceChildren(...shown.map((name) => {
            const option = create("button", `settings-font${name === selected ? " is-selected" : ""}`, name)
            option.style.fontFamily = fontFamily(name)
            option.addEventListener("click", () => {
                preferences.setWritingFont(name)
                showCurrent()
                setOpen(false)
            })
            return option
        }), ...(shown.length ? [] : [microLabel("No font matches", tokens.palette.text_faint)]))
    }
    const closeOutside = (event) => {
        if (!dropdown.contains(event.target)) {
            setOpen(false)
        }
    }
    const setOpen = (shown) => {
        if (shown === isOpen) {
            return
        }
        isOpen = shown
        caret.classList.toggle("is-open", shown)
        if (shown) {
            search.input.value = ""
            renderList()
            popover.hidden = false
            popTogether(popover, true)
            search.input.focus({ preventScroll: true })
            const selected = list.querySelector(".is-selected")
            list.scrollTop = selected ? selected.offsetTop - list.clientHeight / 2 : 0
            document.addEventListener("pointerdown", closeOutside, true)
        } else {
            document.removeEventListener("pointerdown", closeOutside, true)
            popTogether(popover, false).finished.then(() => {
                popover.hidden = !isOpen
            })
        }
    }
    trigger.addEventListener("click", () => setOpen(!isOpen))
    search.input.addEventListener("input", renderList)
    search.input.addEventListener("keydown", (event) => {
        event.stopPropagation()
        if (event.key === "Escape") {
            setOpen(false)
        } else if (event.key === "Enter") {
            list.querySelector(".settings-font")?.click()
        }
    })
    installedFontFamilies().then((families) => {
        installedFonts = families
        if (isOpen) {
            renderList()
        }
    }).catch(() => {})
    showCurrent()
    return dropdown
}

function settingsSheet(app) {
    const library = app.library
    const route = app.navigator.route
    const pageContext = route.kind === "page" ? route : null
    const page = () => (pageContext ? library.page(pageContext.pageId) : null)
    const isPageEditable = () => Boolean(pageContext && page() && !library.isReadOnly(pageContext.pageId))

    let isWheelOpen = false
    const asciiToggle = segmented([{ value: true, title: "On" }, { value: false, title: "Off" }], preferences.showsAsciiBackground(), (value) => preferences.setShowsAsciiBackground(value))
    const asciiSwatchRow = create("div", "settings-swatches")
    const wheel = wheelButton({ orientation: "horizontal", action: () => {
        isWheelOpen = !isWheelOpen
        renderAscii(true)
    } })
    const opacityRange = tokens.background.opacity_range
    const opacity = sizeSlider({ share: rangeShare(preferences.asciiBackgroundOpacity(), opacityRange), length: asciiSliderLength, onChange: (share) => preferences.setAsciiBackgroundOpacity(rangeValue(share, opacityRange)) })
    asciiSwatchRow.append(wheel, opacity)
    const asciiPanelHost = create("div", "settings-panel-host")
    let asciiPanel = null
    const motionToggle = segmented([{ value: false, title: "Still" }, { value: true, title: "Moving" }], preferences.isAsciiBackgroundMoving(), (value) => {
        preferences.setAsciiBackgroundMoving(value)
        renderAscii(true)
    })
    const canvasToggle = segmented([{ value: true, title: "Both" }, { value: false, title: "Exclude canvas" }], preferences.doesAsciiBackgroundMoveInCanvas(), (value) => preferences.setAsciiBackgroundMovesInCanvas(value))
    const renderAscii = (isAnimated) => {
        const current = preferences.asciiBackgroundColor().toUpperCase()
        wheel.update({ isOpen: isWheelOpen })
        if (isWheelOpen && !asciiPanel) {
            asciiPanel = colorPanel({ color: current, onChange: (hex) => preferences.setAsciiBackgroundColor(hex) })
            asciiPanelHost.append(asciiPanel)
            if (isAnimated) {
                popTogether(asciiPanel, true)
            }
        } else if (!isWheelOpen && asciiPanel) {
            const old = asciiPanel
            asciiPanel = null
            popTogether(old, false).finished.then(() => old.remove())
        }
        const isMoving = preferences.isAsciiBackgroundMoving()
        if (isMoving && canvasToggle.hidden) {
            canvasToggle.hidden = false
            if (isAnimated) {
                popTogether(canvasToggle, true)
            }
        } else if (!isMoving && !canvasToggle.hidden) {
            if (isAnimated) {
                popTogether(canvasToggle, false).finished.then(() => {
                    canvasToggle.hidden = !preferences.isAsciiBackgroundMoving()
                })
            } else {
                canvasToggle.hidden = true
            }
        }
    }
    canvasToggle.hidden = !preferences.isAsciiBackgroundMoving()
    renderAscii(false)
    const asciiModule = settingsModule("ASCII", null, asciiToggle, asciiSwatchRow, asciiPanelHost, motionToggle, canvasToggle)

    const leftColumn = create("div", "settings-column", asciiModule)

    const paperToggle = segmented([{ value: "dark", title: "Dark" }, { value: "light", title: "White" }], preferences.paperStyle(), (style) => preferences.setPaperStyle(style))
    const rule = create("span", "settings-rule")
    const rowButton = linkButton({ glyphName: "add_row", title: "Row", tint: tokens.semantic.create, isEnabled: isPageEditable(), action: () => pageContext && library.expand(pageContext.pageId, false) })
    const columnButton = linkButton({ glyphName: "add_column", title: "Column", tint: tokens.semantic.create, isEnabled: isPageEditable(), action: () => pageContext && library.expand(pageContext.pageId, true) })
    const gridButton = linkButton({ glyphName: "guides", title: "Grid", tint: tokens.semantic.view, isOn: preferences.showsGuides(), action: () => {
        preferences.setShowsGuides(!preferences.showsGuides())
        gridButton.update({ isOn: preferences.showsGuides() })
    } })
    const dividerButton = linkButton({ glyphName: "cell_lines", title: "Divider", tint: tokens.semantic.view, isOn: preferences.showsDividers(), action: () => {
        preferences.setShowsDividers(!preferences.showsDividers())
        dividerButton.update({ isOn: preferences.showsDividers() })
    } })
    const paperModule = settingsModule("Paper", null, paperToggle, rule, create("div", "settings-grid", rowButton, columnButton, gridButton, dividerButton))
    const smoothingRange = tokens.ink.smoothing_range
    const penModule = settingsModule("Pen", null, settingsSlider("Smoothing", rangeShare(preferences.inkSmoothing(), smoothingRange), preferences.inkSmoothing().toFixed(1), (share) => {
        preferences.setInkSmoothing(rangeValue(share, smoothingRange))
        return preferences.inkSmoothing().toFixed(1)
    }))
    const textModule = settingsModule("Text", null, fontDropdown())
    const rightColumn = create("div", "settings-column", paperModule, penModule, textModule)

    const settings = syncSettings()
    const owner = field({ placeholder: "Owner", value: settings.owner })
    const repository = field({ placeholder: "Repository", value: settings.repository })
    const branch = field({ placeholder: "Branch", value: settings.branch })
    const token = field({ placeholder: app.sync.hasToken ? "Token stored in Credential Manager" : "Fine-grained token", isSecret: true })
    const failure = create("span", "sync-failure")
    const blocked = create("div", "sync-blocked")
    const save = slabButton("Save", tokens.semantic.create, () => {
        app.sync.configure({ owner: owner.input.value.trim(), repository: repository.input.value.trim(), branch: branch.input.value.trim() }, token.input.value || null)
        app.navigator.show(null)
    })
    const refreshSave = () => setEnabled(save, Boolean(owner.input.value && repository.input.value && branch.input.value))
    for (const input of [owner.input, repository.input, branch.input, token.input]) {
        input.addEventListener("input", refreshSave)
        input.addEventListener("keydown", (event) => event.stopPropagation())
    }
    refreshSave()
    const savedToken = create("div", "sync-saved-token")
    savedToken.hidden = true
    readToken().then((value) => {
        if (!value) {
            return
        }
        let isShown = false
        const masked = "•".repeat(Math.min(value.length, 32))
        const shown = create("div", "sync-saved-token-value", masked)
        const reveal = linkButton({ glyphName: "eye", title: "Show", tint: tokens.semantic.navigation, action: () => {
            isShown = !isShown
            shown.textContent = isShown ? value : masked
            reveal.update({ title: isShown ? "Hide" : "Show", isOn: isShown })
        } })
        const copy = linkButton({ glyphName: "copy", title: "Copy", tint: tokens.semantic.create, action: async () => {
            await window.navigator.clipboard.writeText(value)
            copy.update({ title: "Copied", isOn: true })
            setTimeout(() => copy.update({ title: "Copy", isOn: false }), 1600)
        } })
        savedToken.replaceChildren(microLabel("Saved token", tokens.palette.text_label), shown, create("div", "sync-saved-token-actions", reveal, copy))
        savedToken.hidden = false
    })
    const syncModule = settingsModule("GitHub sync", "", create("div", "sync-fields", owner, create("span", "sync-divider", "/"), repository, create("span", "sync-divider", "|"), branch), token, savedToken, failure, blocked, save)
    const renderSync = () => {
        syncModule.header.detail.textContent = `${app.sync.statusLabel()} · ${app.sync.queuedCount} queued`.toUpperCase()
        failure.textContent = app.sync.status.kind === "failed" ? app.sync.status.message : ""
        failure.hidden = app.sync.status.kind !== "failed"
        blocked.replaceChildren(...[...library.blockedPaths.entries()].sort().map(([path, reason]) => microLabel(`${reason} · ${path}`, tokens.semantic.destructive)))
    }
    renderSync()

    leftColumn.append(syncModule)
    const panels = create("div", "settings-panels", create("div", "settings-columns", leftColumn, rightColumn))
    const sheet = create("div", "settings-sheet", panels)
    sheet.addEventListener("pointerdown", (event) => {
        if (event.target === sheet || event.target === panels) {
            app.navigator.show(null)
        }
    })
    sheet.refresh = () => {
        renderSync()
        renderAscii(false)
        asciiToggle.select(preferences.showsAsciiBackground(), true)
        paperToggle.select(preferences.paperStyle(), true)
    }
    sheet.unsubscribe = app.sync.subscribe(() => renderSync())
    return sheet
}

function buildContent(app, request) {
    const library = app.library
    switch (request.kind) {
    case "newFolder":
        return nameSheet({ heading: "New folder", initial: `Folder ${library.folders(request.parentId).length + 1}`, confirmTitle: "Create", confirmColor: tokens.semantic.create, selectsAll: true, confirm: (title) => {
            const notebook = library.createNotebook(title, request.parentId)
            app.navigator.show(null)
            app.navigator.go({ kind: "notebook", notebookId: notebook.id })
        } })
    case "renameFolder":
        return nameSheet({ heading: "Rename folder", initial: library.notebook(request.notebookId)?.title ?? "", confirmTitle: "Rename", confirmColor: tokens.semantic.edit, confirm: (title) => {
            library.updateNotebook(request.notebookId, { title })
            app.navigator.show(null)
        } })
    case "renameNote": {
        const page = library.page(request.pageId)
        return nameSheet({ heading: "Rename note", initial: page ? library.noteTitle(page) : "", confirmTitle: "Rename", confirmColor: tokens.semantic.edit, confirm: (title) => {
            library.updatePage(request.pageId, { title })
            app.navigator.show(null)
        } })
    }
    case "renameGroup":
        return nameSheet({ heading: "Rename group", initial: library.groups(request.parentId).find((group) => group.id === request.groupId)?.title ?? "", confirmTitle: "Rename", confirmColor: tokens.semantic.edit, confirm: (title) => {
            library.renameGroup(request.groupId, title)
            app.navigator.show(null)
        } })
    case "pickGroup":
        return groupSheet(app, request)
    case "appearance":
        return appearanceSheet(app, request)
    case "move":
        return moveSheet(app, request)
    case "newNote":
        return newNoteSheet(app, request)
    case "settings":
        return settingsSheet(app)
    case "transfer":
        return transferSheet(app, request)
    default:
        return null
    }
}

export class SheetHost {
    constructor(app, request, isReplacing = false) {
        this.app = app
        this.request = request
        this.isNaming = isNaming(request)
        this.isFullScreen = isFullScreen(request)
        this.isReplacing = isReplacing
        this.isPushed = request.kind === "settings"
        this.isRaised = false
        this.element = create("div", `sheet-host ${this.isNaming ? "is-naming" : this.isFullScreen ? "is-settings" : "is-overlay"}${this.isPushed ? " is-pushed" : ""}`)
        this.backdrop = create("div", "sheet-backdrop")
        this.backdrop.addEventListener("pointerdown", () => app.navigator.show(null))
        this.content = buildContent(app, request)
        this.frame = create("div", "sheet-frame", this.content)
        this.frame.addEventListener("pointerdown", (event) => {
            if (event.target === this.frame) {
                app.navigator.show(null)
            }
        })
        this.element.append(this.backdrop, this.frame)
        this.element.addEventListener("keydown", (event) => {
            if (event.key === "Escape") {
                app.navigator.show(null)
            }
        })
        app.overlayHost.append(this.element)
        this.enter()
    }

    keyboardLift() {
        return Math.max(this.app.keyboardHeight, 0) + 24
    }

    enter() {
        if (this.isNaming) {
            this.frame.style.paddingBottom = `${this.keyboardLift()}px`
            this.frame.style.transform = `translateY(${this.frame.offsetHeight}px)`
            this.content.focusTarget?.focus({ preventScroll: true })
            this.raiseTimer = setTimeout(() => this.raise(), duration("keyboard") * 2)
            return
        }
        if (this.isPushed) {
            this.push(true)
            return
        }
        this.backdrop.style.opacity = "1"
        if (this.isReplacing && this.isFullScreen) {
            animate(this.content, [{ opacity: 0 }, { opacity: 1 }], { milliseconds: duration("overlay_leave"), curveName: "power_two_out" })
            animate(this.content.firstElementChild ?? this.content, [{ opacity: 0, transform: "translateY(24px) scale(0.98)" }, { opacity: 1, transform: "translateY(0) scale(1)" }], { milliseconds: duration("overlay_enter"), curveName: "power_two_out", delay: duration("overlay_leave") / 2 })
            this.content.riseParts?.()
            return
        }
        animate(this.backdrop, [{ opacity: 0 }, { opacity: 1 }], { milliseconds: duration("overlay_enter"), curveName: "power_two_out" })
        if (this.isFullScreen) {
            animate(this.content, [{ transform: `translateY(${-this.frame.offsetHeight}px)` }, { transform: "translateY(0)" }], { milliseconds: duration("sheet_drop"), curveName: "power_two_out" })
            this.content.riseParts?.()
        } else {
            animate(this.content, [{ opacity: 0, transform: "translateY(24px) scale(0.94)" }, { opacity: 1, transform: "translateY(0) scale(1)" }], { milliseconds: duration("overlay_enter"), curveName: "power_two_out" })
        }
    }

    push(isEntering) {
        const height = window.innerHeight
        const options = { milliseconds: duration("sheet_drop"), curveName: "power_three_in_out", fill: "forwards" }
        const sheetTravel = [this.frame, isEntering ? -height : 0, isEntering ? 0 : -height]
        const pushed = [this.app.screenHost, this.app.navLayer, this.app.topBarHost].map((element) => [element, isEntering ? 0 : height, isEntering ? height : 0])
        this.pushAnimations?.forEach((running) => running.cancel())
        this.pushAnimations = [sheetTravel, ...pushed].map(([element, from, to]) => animate(element, [{ transform: `translateY(${from}px)` }, { transform: `translateY(${to}px)` }], options))
        return Promise.all(this.pushAnimations.map((running) => running.finished)).then(() => {
            if (!isEntering) {
                this.pushAnimations.forEach((running) => running.cancel())
            }
        })
    }

    raise(milliseconds = duration("keyboard")) {
        clearTimeout(this.raiseTimer)
        if (this.isLeaving) {
            return
        }
        this.isRaised = true
        this.frame.style.transition = `transform ${milliseconds}ms ${curve("keyboard")}, padding-bottom ${milliseconds}ms ${curve("keyboard")}`
        this.backdrop.style.transition = `opacity ${milliseconds}ms ${curve("keyboard")}`
        this.frame.style.paddingBottom = `${this.keyboardLift()}px`
        this.frame.style.transform = "translateY(0)"
        this.backdrop.style.opacity = "1"
    }

    keyboardChanged() {
        if (this.isNaming && !this.isLeaving) {
            this.raise()
        }
    }

    refresh() {
        this.content.refresh?.()
    }

    handOff() {
        this.isLeaving = true
        this.content.unsubscribe?.()
        this.element.style.pointerEvents = "none"
        if (this.isPushed) {
            this.push(false).then(() => this.element.remove())
            return
        }
        const milliseconds = duration("overlay_leave")
        animate(this.content.firstElementChild ?? this.content, [{ opacity: 1, transform: "translateY(0) scale(1)" }, { opacity: 0, transform: "translateY(-24px) scale(0.98)" }], { milliseconds, curveName: "power_two_in", fill: "forwards" })
        setTimeout(() => this.element.remove(), milliseconds / 2 + duration("overlay_enter"))
    }

    leave() {
        this.isLeaving = true
        clearTimeout(this.raiseTimer)
        this.content.unsubscribe?.()
        this.element.style.pointerEvents = "none"
        let milliseconds = duration("overlay_leave")
        if (this.isPushed) {
            return this.push(false).then(() => this.element.remove())
        }
        if (this.isNaming) {
            milliseconds = duration("keyboard")
            document.activeElement?.blur?.()
            this.frame.style.transition = `transform ${milliseconds}ms ${curve("keyboard")}`
            this.backdrop.style.transition = `opacity ${milliseconds}ms ${curve("keyboard")}`
            this.frame.style.transform = `translateY(${this.frame.offsetHeight}px)`
            this.backdrop.style.opacity = "0"
        } else if (this.isFullScreen) {
            milliseconds = duration("sheet_drop")
            this.backdrop.getAnimations().forEach((running) => running.cancel())
            this.backdrop.style.opacity = "0"
        } else {
            animate(this.content, [{ opacity: 1, transform: "scale(1)" }, { opacity: 0, transform: "scale(0.96)" }], { milliseconds, curveName: "power_two_in", fill: "forwards" })
            animate(this.backdrop, [{ opacity: 1 }, { opacity: 0 }], { milliseconds, curveName: "power_two_in", fill: "forwards" })
        }
        return new Promise((resolve) => setTimeout(() => {
            this.element.remove()
            resolve()
        }, milliseconds))
    }
}

