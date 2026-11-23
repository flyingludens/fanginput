/**
 * 设置页 UI：用官方 @material/web 组件搭，不自己画控件。
 * 与 Swift 的通信：window.webkit.messageHandlers.dsh.postMessage({cmd, ...})
 * 页面骨架 / 紧凑下拉帮助函数在下方内联（fang-input 自有，不再依赖库的 DOM 层）。
 */
// ---- 页面骨架 / 下拉帮助函数（本应用自有；原先在库的 DOM 层，现内联在此）----
const el = (tag, className, text) => {
  const node = document.createElement(tag)
  if (className) node.className = className
  if (text !== undefined) node.textContent = text
  return node
}
function createPageShell({ sidebar, detail }) {
  const app = el('div', 'fd-page-shell')
  for (const child of [sidebar, el('div', 'fd-vdiv'), detail]) { if (child) app.appendChild(child) }
  return app
}
function createSidebar({ brand, items, active, onNavigate }) {
  const root = el('div', 'fd-sidebar')
  if (brand) root.appendChild(el('div', 'fd-brand', brand))
  for (const item of items) {
    const b = el('button', 'fd-nav' + (item.id === active ? ' active' : ''))
    b.innerHTML = `<svg viewBox="0 0 24 24">${item.icon}</svg>`
    b.appendChild(el('span', null, item.title))
    b.onclick = () => onNavigate(item.id)
    root.appendChild(b)
  }
  return root
}
function createDetailPane({ title, onClose, children }) {
  const root = el('div', 'fd-detail')
  const head = el('div', 'fd-detail-head')
  head.appendChild(el('div', 'fd-detail-title', title))
  head.appendChild(el('div', 'fd-spacer'))
  const close = document.createElement('md-icon-button')
  close.setAttribute('aria-label', '关闭')
  close.innerHTML = '<md-icon><svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6L6 18"/></svg></md-icon>'
  close.onclick = onClose
  head.appendChild(close)
  root.appendChild(head)
  const body = el('div', 'fd-detail-body')
  for (const child of Array.isArray(children) ? children : [children]) { if (child) body.appendChild(child) }
  root.appendChild(body)
  return root
}
function createStandaloneShell({ title, children }) {
  const root = el('div', 'fd-standalone')
  root.appendChild(el('h1', 'fd-window-title', title))
  for (const child of Array.isArray(children) ? children : [children]) { if (child) root.appendChild(child) }
  return root
}
function createGroupCard(children) {
  const c = el('div', 'fd-card')
  for (const child of Array.isArray(children) ? children : [children]) { if (child) c.appendChild(child) }
  return c
}
function createRow(children) {
  const r = el('div', 'fd-row')
  for (const child of Array.isArray(children) ? children : [children]) { if (child) r.appendChild(child) }
  return r
}
function createRowLabel(text) { return el('span', 'fd-row-label', text) }
function createGrow() { return el('span', 'fd-grow') }

/**
 * 自定义输入框（细边框圆角矩形，非 MD 外观）：标签 + 输入框 + 校验反馈。
 * validate(raw) 返回 {ok:true,value} 或 {ok:false,msg}；有效时回调 onValid(value)。
 * 结构对应 fang-styles.css 的 .fd-input / .fd-input-box / .fd-input-el；类名 fd-* 前缀、几何读令牌。
 */
function createInput({ label, value, suffix, placeholder, validate, onValid }) {
  // 标准设置行：标签在左、控件在右（与 inputPane / appearancePane 的 row 一致），
  // 校验错误用行内红字（不新增竖向结构）。
  const rowEl = el('div', 'fd-row')
  rowEl.setAttribute('data-state', '')
  rowEl.appendChild(el('span', 'fd-row-label', label))
  rowEl.appendChild(el('span', 'fd-grow'))
  const err = el('span', 'fd-input-error')
  rowEl.appendChild(err)
  const box = el('div', 'fd-input-box')
  const inp = document.createElement('input')
  inp.className = 'fd-input-el'
  inp.type = 'text'
  if (suffix) inp.inputMode = 'numeric'
  if (placeholder) inp.setAttribute('placeholder', placeholder)
  inp.value = value === undefined || value === null ? '' : String(value)
  box.appendChild(inp)
  if (suffix) box.appendChild(el('span', 'fd-input-suffix', suffix))
  rowEl.appendChild(box)
  let current = inp.value
  const check = (commit) => {
    const r = validate ? validate(inp.value) : { ok: true, value: inp.value }
    if (!r.ok) {
      rowEl.setAttribute('data-state', 'error')
      err.textContent = r.msg || '输入不合法'
      return false
    }
    rowEl.setAttribute('data-state', 'ok')
    err.textContent = ''
    if (commit && r.value !== current) { current = r.value; if (onValid) onValid(r.value) }
    return true
  }
  inp.addEventListener('input', () => check(false))
  inp.addEventListener('change', () => check(true))
  inp.addEventListener('blur', () => check(true))
  inp.addEventListener('keydown', (e) => { if (e.key === 'Enter' && check(true)) inp.blur() })
  return rowEl
}

let openMenuClose = null
function createSelect({ options, value, onChange }) {
  const sel = el('div', 'fd-select')
  const text = el('span', 'fd-select-text')
  const chev = el('span', 'fd-select-chevron')
  chev.innerHTML = '<svg viewBox="0 0 24 24" width="100%" height="100%"><path d="M6.5 9.5l5.5 5.5 5.5-5.5" fill="none" stroke="currentColor" stroke-width="2"/></svg>'
  sel.append(text, chev)
  let cur = value
  let menuEl = null
  const sync = () => { const o = options.find((x) => x.value === cur); text.textContent = o ? o.label : '' }
  sync()
  const close = () => {
    if (!menuEl) return
    const old = menuEl
    menuEl = null
    sel.removeAttribute('data-open')
    old.removeAttribute('data-open')
    if (openMenuClose === close) openMenuClose = null
    setTimeout(() => old.remove(), 140)
  }
  sel.onclick = (ev) => {
    ev.stopPropagation()
    if (menuEl) { close(); return }
    if (openMenuClose) openMenuClose()
    sel.setAttribute('data-open', '')
    openMenuClose = close
    menuEl = el('div', 'fd-menu')
    for (const o of options) {
      const item = el('div', 'fd-menu-item')
      if (o.value === cur) item.setAttribute('data-selected', '')
      const t = el('span'); t.textContent = o.label
      item.appendChild(t)
      if (o.value === cur) {
        const c = el('span', 'fd-menu-check')
        c.innerHTML = '<svg viewBox="0 0 24 24" width="100%" height="100%"><path d="M4.5 12.5l5 5 10-11" fill="none" stroke="currentColor" stroke-width="2"/></svg>'
        item.appendChild(c)
      }
      item.onclick = (e) => { e.stopPropagation(); cur = o.value; sync(); close(); onChange(o.value) }
      menuEl.appendChild(item)
    }
    document.body.appendChild(menuEl)
    const r = sel.getBoundingClientRect()
    menuEl.style.left = r.left + 'px'
    menuEl.style.top = (r.bottom + 4) + 'px'
    menuEl.style.width = r.width + 'px'
    requestAnimationFrame(() => menuEl.setAttribute('data-open', ''))
    setTimeout(() => document.addEventListener('click', close, { once: true }), 0)
  }
  return sel
}
const send = (payload) => {
  try { window.webkit.messageHandlers.dsh.postMessage(payload) } catch (e) { console.log('no bridge', payload) }
}

const SECTIONS = [
  { id: 'input', title: '输入', icon: '<path d="M4 5h16v10H4z" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M7 8h2M11 8h2M15 8h2M7 11h10" stroke="currentColor" stroke-width="1.5"/>' },
  { id: 'hotkey', title: '快捷键', icon: '<rect x="3" y="6" width="18" height="12" rx="2" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M6 10h1M9 10h1M12 10h1M15 10h1M6 13h6" stroke="currentColor" stroke-width="1.5"/>' },
  { id: 'context', title: '上下文', icon: '<path d="M6 4v16M18 4v16M9 9h6M9 12h6M9 15h4" fill="none" stroke="currentColor" stroke-width="1.5"/>' },
  { id: 'appearance', title: '外观', icon: '<path d="M12 3a9 9 0 100 18c1.7 0 2.5-1 2.5-2 0-1.6-1.5-1.7-1.5-3 0-1.1.9-2 2-2h1.5A3.5 3.5 0 0021 10.5C21 6.4 17 3 12 3z" fill="none" stroke="currentColor" stroke-width="1.5"/><circle cx="7.5" cy="10.5" r="1.2" fill="currentColor"/><circle cx="12" cy="7.5" r="1.2" fill="currentColor"/><circle cx="16.5" cy="10.5" r="1.2" fill="currentColor"/>' },
  { id: 'model', title: '模型', icon: '<rect x="6" y="6" width="12" height="12" rx="2" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M9 3v3M15 3v3M9 18v3M15 18v3M3 9h3M3 15h3M18 9h3M18 15h3" stroke="currentColor" stroke-width="1.5"/>' },
  { id: 'dictionary', title: '词库', icon: '<path d="M5 4h9a3 3 0 013 3v13H8a3 3 0 00-3 3z" fill="none" stroke="currentColor" stroke-width="1.5"/>' },
  { id: 'about', title: '关于', icon: '<circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M12 11v5M12 8h.01" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"/>' },
]

/** 主题色预设：深色底上原样显示，覆盖常见取向。默认纯黑。 */
const THEME_PRESETS = [
  { name: '黑', hex: '#000000' },
  { name: '朱红', hex: '#c3272b' },
  { name: '蓝', hex: '#1565c0' },
  { name: '青', hex: '#00838f' },
  { name: '绿', hex: '#2e7d32' },
  { name: '紫', hex: '#6a1b9a' },
  { name: '橙', hex: '#ef6c00' },
  { name: '粉', hex: '#d81b60' },
]

/** 把主题色应用到当前页面（改 --md-sys-color-*），失败静默（测试环境无此全局）。 */
function applyTheme(hex) {
  if (typeof window.__fangApplyTheme === 'function') window.__fangApplyTheme(hex)
}

let state = {
  section: 'input',
  themeColor: '#000000',
  englishSwitchKey: 'shift',
  contextLength: 400,
  prefs: { asciiPunct: false, polishEnabled: true, fuzzyPinyin: false, animations: true },
  profiles: [],
  selectedProfileID: null,
  disabledProfileIDs: [],
  dicts: [],
}

function render() {
  const app = document.getElementById('app')
  app.innerHTML = ''
  app.style.display = 'flex'

  // 独立编辑窗口：整页只有表单 + 动作行（无侧栏、无列表）
  if (state.mode === 'editor-window') {
    const parts = editorPane()
    const shell = createStandaloneShell({
      title: state.editor.isNew ? '配置新模型' : '编辑模型',
      children: [parts.form, parts.actions],
    })
    app.appendChild(shell)
    return
  }

  const side = createSidebar({
    brand: '小方输入法',
    items: SECTIONS,
    active: state.section,
    onNavigate: (id) => { state.section = id; render() },
  })
  let content
  if (state.section === 'input') content = inputPane()
  if (state.section === 'hotkey') content = hotkeyPane()
  if (state.section === 'context') content = contextPane()
  if (state.section === 'appearance') content = appearancePane()
  if (state.section === 'model') content = modelPane()
  if (state.section === 'dictionary') content = dictPane()
  if (state.section === 'about') content = aboutPane()
  const detailPane = createDetailPane({
    title: SECTIONS.find(s => s.id === state.section).title,
    onClose: () => send({ cmd: 'close' }),
    children: content,
  })
  app.appendChild(createPageShell({ sidebar: side, detail: detailPane }))
}

// 业务面板里的布局部件委托给库组件。
function card(children) { return createGroupCard(children) }
function row(children) { return createRow(children) }
function label(text) { return createRowLabel(text) }
function grow() { return createGrow() }

function inputPane() {
  const frag = document.createDocumentFragment()
  const items = [
    ['asciiPunct', '半角标点'],
    ['polishEnabled', '润色建议'],
    ['fuzzyPinyin', '模糊音'],
    ['animations', '动画'],
  ]
  const rows = items.map(([key, text]) => {
    const sw = document.createElement('md-switch')
    sw.selected = !!state.prefs[key]
    sw.addEventListener('change', () => {
      state.prefs[key] = sw.selected
      send({ cmd: 'setPref', key, value: sw.selected })
    })
    return row([label(text), grow(), sw])
  })
  frag.appendChild(card(rows))
  return frag
}

/**
 * 快捷键面板：中英切换键（轻点切换，不必切输入法）+ 润色建议热键（固定 ⌘;）。
 */
function hotkeyPane() {
  const frag = document.createDocumentFragment()
  const rows = []

  const switchRow = row([label('中英切换键'), grow()])
  switchRow.appendChild(createSelect({
    options: [
      { value: 'shift', label: 'Shift' },
      { value: 'control', label: 'Control' },
      { value: 'none', label: '关闭' },
    ],
    value: state.englishSwitchKey,
    onChange: (v) => {
      state.englishSwitchKey = v
      send({ cmd: 'setSwitchKey', value: v })
      render()
    },
  }))
  rows.push(switchRow)

  const polishRow = row([label('润色建议'), grow()])
  const polishKey = el('span', null, '⌘ ;')
  polishKey.style.opacity = '0.7'
  polishRow.appendChild(polishKey)
  rows.push(polishRow)

  frag.appendChild(card(rows))
  return frag
}

/**
 * 上下文面板：润色/续写时从光标前读取的最大字数。
 */
function contextPane() {
  const frag = document.createDocumentFragment()
  // 用自创的细边框圆角输入框（非 MD 外观），带校验反馈。
  const field = createInput({
    label: '上下文读取长度',
    suffix: '字',
    value: state.contextLength,
    validate: (raw) => {
      const n = Number(String(raw).trim())
      if (!Number.isFinite(n)) return { ok: false, msg: '请输入数字' }
      if (n < 100 || n > 4000) return { ok: false, msg: '范围 100–4000' }
      return { ok: true, value: Math.trunc(n) }
    },
    onValid: (n) => { state.contextLength = n; send({ cmd: 'setContextLength', value: n }) },
  })
  frag.appendChild(card([field]))
  return frag
}

/**
 * 外观面板：主题色。
 * 预设色板快选（深色底上原样显示）；选色即时应用到整页（applyTheme），并持久化到后端。
 */
function appearancePane() {
  const frag = document.createDocumentFragment()

  const setColor = (hex) => {
    state.themeColor = hex
    applyTheme(hex)
    send({ cmd: 'setThemeColor', hex })
    render()   // 重画以更新选中态
  }

  // 预设色板
  const swatches = document.createElement('div')
  swatches.className = 'fd-color-presets'
  for (const p of THEME_PRESETS) {
    const b = document.createElement('button')
    b.type = 'button'
    b.className = 'fd-color-preset'
    b.title = p.name
    b.setAttribute('aria-label', p.name)
    b.style.backgroundColor = p.hex
    const active = (state.themeColor || '').toLowerCase() === p.hex.toLowerCase()
    b.setAttribute('aria-pressed', active ? 'true' : 'false')
    b.onclick = () => setColor(p.hex)
    swatches.appendChild(b)
  }
  const presetRow = row([label('主题色'), grow(), swatches])

  frag.appendChild(card([presetRow]))
  return frag
}

/**
 * 自绘下拉。
 *
 * 为什么自绘：MD 官方只有 md-outlined-select（浮动标签）与 md-filled-select（实心+标签行），
 * 都是 56 高的触屏规格；用户要的是 30 高的紧凑井状下拉，官方没有对应 variant。
 * STYLE_SPEC §1.1「没有官方 variant 再用官方令牌组合」——这里触发器自绘，
 * 外观全部读 MD 令牌（surface-container-high、outline、shape small、typescale label-large）。
 *
 * @param {object} o
 * @param {Array<{value:string,label:string}>} o.options
 * @param {string} o.value
 * @param {(v:string)=>void} o.onChange
 */

function modelPane() {
  const frag = document.createDocumentFragment()

  // 当前模型：自绘紧凑下拉（30 高井状 + 下箭头）
  const selRow = row([label('当前模型'), grow()])
  const enabled = state.profiles.filter(p => !state.disabledProfileIDs.includes(p.id))
  selRow.appendChild(createSelect({
    options: enabled.map(p => ({ value: p.id, label: p.name || p.model })),
    value: state.selectedProfileID,
    onChange: (v) => {
      state.selectedProfileID = v
      send({ cmd: 'selectModel', id: v })
      render()
    },
  }))
  frag.appendChild(card([selRow]))

  // 已配置模型列表
  const rows = []
  const addRow = row([label('配置新模型'), grow()])
  addRow.classList.add('fd-clickable')
  addRow.onclick = () => send({ cmd: 'newModel' })
  rows.push(addRow)

  state.profiles.forEach(p => {
    const enabled = !state.disabledProfileIDs.includes(p.id)
    const sw = document.createElement('md-switch')
    sw.selected = enabled
    sw.addEventListener('change', () => send({ cmd: 'toggleModel', id: p.id, value: sw.selected }))
    const name = label(p.name || p.model)
    if (!enabled) name.style.opacity = '0.6'
    const r = row([name, grow(), sw])
    r.classList.add('fd-clickable')
    r.addEventListener('dblclick', () => send({ cmd: 'editModel', id: p.id }))
    rows.push(r)
  })
  frag.appendChild(card(rows))
  return frag
}

function currentModelName() {
  const p = state.profiles.find(x => x.id === state.selectedProfileID)
  return p ? (p.name || p.model) : '未配置'
}

/** 模型编辑页：全部用官方组件（md-outlined-text-field / md-filled-select / md-*-button）。
 *  错误提示走字段自带的 error + errorText —— 显示在字段内部、不改变布局（MD 规范行为）。 */
function editorPane() {
  const st = state.editor
  const frag = document.createDocumentFragment()

  /**
   * 编辑页表单。
   * 标签在左、控件在右（外部标签，不用字段的浮动标签）——
   * 这样「提供商」这种没有浮动标签的控件与其它行外观一致。
   * 错误提示走官方字段的 error + errorText（显示在字段内，不改变布局）。
   */

  // 提供商：自绘下拉（官方只有 56 高的 outlined/filled 两种）
  const provider = createSelect({
    options: [
      { value: 'openai', label: 'OpenAI 兼容' },
      { value: 'custom', label: '自定义' },
    ],
    value: st.provider,
    onChange: (v) => {
      st.provider = v
      if (v === 'openai') {
        if (!ep.field.value) ep.field.value = 'https://api.openai.com/v1/chat/completions'
        if (!m.field.value) m.field.value = 'gpt-4o-mini'
        if (!n.field.value) n.field.value = m.field.value
      }
    },
  })

  // 字段：无内置 label（标签由左侧列提供）；错误提示写在框内，不占布局
  const mkField = (value, opts = {}) => {
    const box = document.createElement('div')
    box.className = 'fd-field-box'
    const f = document.createElement('md-outlined-text-field')
    f.label = ''
    f.value = value || ''
    if (opts.type) f.type = opts.type
    const err = document.createElement('span')
    err.className = 'fd-field-error-inline'
    box.append(f, err)
    return { box, field: f, err }
  }

  const n = mkField(st.name)
  const ep = mkField(st.endpoint)
  const k = mkField(st.key, { type: 'password' })
  const m = mkField(st.model)

  const fields = { name: n, endpoint: ep, key: k, model: m }
  Object.entries(fields).forEach(([key, slot]) => {
    slot.field.addEventListener('input', () => {
      st[key] = slot.field.value
      setFieldError(slot, '')
    })
  })

  // 表单：与设置页统一的「卡片 + 行」表格形态。
  // 每行标签在左（定宽成列）、控件在右撑满，行间发丝分隔，与 inputPane / modelPane 同源。
  const fieldRow = (text, slot) => row([label(text), slot.box])
  const form = card([
    row([label('提供商'), provider]),
    fieldRow('名称', n),
    fieldRow('端点', ep),
    fieldRow('密钥', k),
    fieldRow('模型', m),
  ])
  form.classList.add('fd-editor-card')
  // 动作行：官方按钮
  const actions = document.createElement('div')
  actions.className = 'fd-editor-actions'

  const bFetch = document.createElement('md-text-button')
  bFetch.textContent = '拉取模型'
  bFetch.onclick = () => send({ cmd: 'fetchModels', endpoint: ep.field.value, key: k.field.value })

  const bTest = document.createElement('md-text-button')
  bTest.textContent = '测试连接'
  bTest.onclick = () => send({ cmd: 'testConnection', endpoint: ep.field.value, key: k.field.value, model: m.field.value })

  const bCancel = document.createElement('md-text-button')
  bCancel.textContent = '取消'
  bCancel.onclick = () => send({ cmd: 'closeEditor' })

  const bSave = document.createElement('md-filled-button')
  bSave.textContent = '保存'
  bSave.onclick = () => send({
    cmd: 'saveModel',
    profile: {
      id: st.id,
      name: n.field.value,
      endpoint: ep.field.value,
      model: m.field.value,
    },
    key: k.field.value,
  })

  // MD dialog actions：一整组右对齐，不拆成左右两堆。
  // 顺序按 MD 惯例：辅助动作在前、确认动作最后（最右）。
  actions.append(bFetch, bTest)
  if (!st.isNew) {
    const bDel = document.createElement('md-text-button')
    bDel.textContent = '删除'
    bDel.classList.add('fd-danger')
    bDel.onclick = () => send({ cmd: 'deleteModel', id: st.id })
    actions.append(bDel)
  }
  actions.append(bCancel, bSave)
  actions.slot = 'actions'

  // 暴露给校验用
  window.__editorFields = fields
  return { form, actions }
}

/** 表单校验：错误直接写到对应字段（error + errorText），不插额外的行。 */
function validateEditor() {
  const f = window.__editorFields
  if (!f) return false
  let ok = true
  const check = (slot, cond, msg) => {
    if (cond) setFieldError(slot, '')
    else { setFieldError(slot, msg); ok = false }
  }
  check(f.name, f.name.field.value.trim().length > 0, '请填写名称')
  check(f.endpoint, /^https:\/\/.+/.test(f.endpoint.field.value.trim()), '端点需以 https:// 开头')
  check(f.model, f.model.field.value.trim().length > 0, '请填写模型')
  return ok
}

function dictPane() {
  const frag = document.createDocumentFragment()
  const rows = []
  const addRow = row([label('＋ 添加词库'), grow()])
  addRow.classList.add('fd-clickable')
  addRow.onclick = () => send({ cmd: 'importDict' })
  rows.push(addRow)
  state.dicts.forEach(d => {
    const sw = document.createElement('md-switch')
    sw.selected = !!d.enabled
    sw.addEventListener('change', () => send({ cmd: 'toggleDict', id: d.id, value: sw.selected }))
    const name = label(d.title)
    const r = row([name, grow(), sw])
    rows.push(r)
  })
  frag.appendChild(card(rows))
  return frag
}


// Swift 注入初始状态后调用
window.__setState = (json) => {
  state = Object.assign(state, JSON.parse(json))
  applyTheme(state.themeColor)
  render()
}

/** 局部状态更新（切编辑页/回列表），不重建整个 state */
window.__patchState = (json) => {
  state = Object.assign(state, JSON.parse(json))
  render()
}

/** 把校验错误写到对应字段（MD：error + errorText 显示在字段内，不改变布局） */
/** 错误提示写在字段旁的预留区（绝对定位），不改变布局 */
window.__setFieldError = (json) => {
  const errs = JSON.parse(json)
  const f = window.__editorFields
  if (!f) return
  Object.entries(f).forEach(([k, slot]) => setFieldError(slot, errs[k] || ''))
}

/**
 * 字段错误：边框变红（官方 error 属性，保留 MD 视觉信号），
 * 文本写在框内右侧（绝对定位，不占布局、不改变行高）。
 */
function setFieldError(slot, msg) {
  slot.field.error = !!msg
  slot.field.errorText = ''          // 不用官方支持文本（会撑高字段）
  slot.err.textContent = msg || ''
  slot.err.classList.toggle('fd-show', !!msg)
}

/** 拉取模型后填入「模型」字段 */
window.__setModelValue = (v) => {
  const f = window.__editorFields
  if (f && f.model) { f.model.field.value = v; if (state.editor) state.editor.model = v }
}

/** 关于：图标 + 作者 / 协议 / 仓库 / 版本（标准设置行，与全局一致）。 */
function aboutPane() {
  const frag = document.createDocumentFragment()

  const head = el('div', 'fd-about-head')
  const img = el('img', 'fd-about-icon')
  img.src = 'fang-icon.png'
  img.alt = '小方输入法'
  head.appendChild(img)
  const titles = el('div', 'fd-about-titles')
  titles.appendChild(el('div', 'fd-about-name', '小方输入法'))
  titles.appendChild(el('div', 'fd-about-version', '基于 librime 的拼音输入法'))
  head.appendChild(titles)
  frag.appendChild(card([head]))

  const rows = []
  rows.push(row([label('作者'), grow(), el('span', 'fd-about-value', 'flyingludens')]))
  rows.push(row([label('开源协议'), grow(), el('span', 'fd-about-value', 'MIT')]))
  const repoRow = row([label('代码仓库'), grow()])
  const link = el('button', 'fd-about-link', '@flyingludens/fang-input ↗')
  link.onclick = () => send({ cmd: 'openURL', url: 'https://github.com/flyingludens/fang-input' })
  repoRow.appendChild(link)
  rows.push(repoRow)
  rows.push(row([label('版本号'), grow(), el('span', 'fd-about-value', String(state.appVersion || '0.1'))]))
  frag.appendChild(card(rows))

  return frag
}

// 首帧先应用默认主题色（Swift 推初始状态后 __setState 会再应用用户选择）。
applyTheme(state.themeColor)
render()
