// Dev-only static type contracts for the HtmlDialog panel Ruby <-> JS edge and shared kit modules.
// Checked offline by `make typecheck-js` (`tsc --noEmit`); never shipped in `dist/ph_composer.rbz`.
// Message keys in `PanelInboundMessages` and `PanelOutboundMessages` are cross-checked against
// `PhComposer::PanelMessages::INBOUND` and `OUTBOUND` in `tests/ruby/panel_messages_test.rb`.

interface Window {
  sketchup?: {
    ph_composer_message?: (raw: string) => void;
    ph_composer_agent_access?: (raw: string) => void;
    ph_composer_support?: (raw: string) => void;
    ph_composer_runtime?: (raw: string) => void;
  };
}

interface PanelMessagePart {
  text?: string;
  quantity?: string;
  unit?: string;
  value?: number;
}

interface PanelOutcome<T = any> {
  status: "completed" | "refused" | "failed" | "busy" | "pending" | "cancelled" | string;
  code: string;
  message: string;
  effect: "none" | "committed" | "rolled_back" | "unknown" | string;
  revision?: number | null;
  value?: T | null;
  affected?: Array<{ kind: string; id: string; change: string }>;
  findings?: Array<any>;
  detail?: {
    error_class?: string;
    incident?: string;
    cause?: string;
    detail?: any;
    [key: string]: any;
  } | null;
  proposal_digest?: string | null;
  sequence?: number;
  message_parts?: PanelMessagePart[];
}

interface PanelRowSplice {
  field: string;
  start: number;
  remove: number;
  rows: any[];
}

interface PanelPreferencesSnapshot {
  unit_system?: "SI" | "IP";
  dimension_formats?: Record<string, { SI?: string; IP?: string }>;
  number_format?: { locale?: string; decimal?: string };
  table_views?: Record<string, string>;
}

interface PanelDiagnosticFrame {
  file: string;
  line: number;
  method: string;
}

interface PanelInboundMessages {
  "panel.ready": Record<string, never>;
  "panel.diagnostic": {
    event: string;
    section: string | null;
    error_class: string;
    frames: PanelDiagnosticFrame[];
  };
  "panel.support": {
    incident: string;
  };
  "panel.undo": {
    session: string | null;
  };
  "panel.redo": {
    session: string | null;
  };
  "panel.focus": Record<string, never>;
  "panel.visibility": {
    state: "hidden" | "visible";
  };
  "panel.resync": {
    session: string | null;
    base_sequence: number;
  };
  "panel.setup_entries": Record<string, never>;
  "panel.setup_open": {
    name: string;
  };
  "feedback.context": {
    request_id: string;
    active_tab: string;
    incident: string | null;
    preview: any;
  };
  "feedback.submit": {
    request_id: string;
    category: string;
    message: string;
    reply_to: string;
    active_tab: string;
    include_diagnostics: boolean;
    capture_id: string | null;
    incident: string | null;
  };
  "feedback.cancel": {
    request_id: string;
  };
  "feedback.mailto": {
    category: string;
    message: string;
    active_tab: string;
  };
  "action.invoke": {
    request_id: string;
    session: string | null;
    name: string;
    params: Record<string, any>;
    expected_revision?: number | null;
  };
  "action.status": {
    request_id: string;
    session: string | null;
    expected_revision?: number | null;
  };
  "view.invoke": {
    request_id: string;
    session: string | null;
    name: string;
    params: Record<string, any>;
  };
  "setup.invoke": {
    request_id: string;
    session: string | null;
    name: string;
    params: Record<string, any>;
  };
  "query.invoke": {
    request_id: string;
    session: string | null;
    name: string;
    params: Record<string, any>;
  };
  "file_export.invoke": {
    request_id: string;
    session: string | null;
    name: string;
    params: Record<string, any>;
  };
  "preferences.set": {
    request_id: string;
    key: string;
    value: string;
    scope?: string;
    system?: string;
  };
  "export.start": {
    request_id: string;
    session: string | null;
    repairs: any[];
    exporter: string | null;
  };
  "export.preflight": {
    request_id: string;
    session: string | null;
  };
  "export.status": {
    request_id: string;
    session: string | null;
    task_id: string;
    part?: string;
    cursor?: string;
  };
  "export.cancel": {
    request_id: string;
    session: string | null;
    task_id: string;
  };
  "export.latest": {
    request_id: string;
    session: string | null;
  };
}

interface PanelRequestResultPayload {
  request_id: string;
  session: string | null;
  outcome: PanelOutcome;
  presentation_sequence?: number;
}

interface PanelSnapshotPayload {
  section_aliases?: Record<string, string>;
  product: string;
  version: string;
  build: { build: string; commit: string | null };
  session: string | null;
  revision: number | null;
  file_name: string | null;
  edit_path: any[];
  preferences?: PanelPreferencesSnapshot;
  sections: Record<string, PanelOutcome>;
  presentation_sequence?: number;
}

interface PanelDeltaPayload {
  session: string;
  revision: number;
  edit_path: any[];
  sections: Record<string, PanelOutcome>;
  authoritative: boolean;
  row_splices?: Record<string, PanelRowSplice>;
  base_sequence: number;
  presentation_sequence: number;
}

interface PanelOutboundMessages {
  "panel.snapshot": PanelSnapshotPayload;
  "panel.delta": PanelDeltaPayload;
  "action.result": PanelRequestResultPayload;
  "view.result": PanelRequestResultPayload;
  "setup.result": PanelRequestResultPayload;
  "query.result": {
    request_id: string;
    session: string | null;
    outcome: PanelOutcome;
  };
  "file_export.result": {
    request_id: string;
    session: string | null;
    outcome: PanelOutcome;
  };
  "preferences.result": {
    request_id: string;
    status: string;
    message: string;
    preferences?: PanelPreferencesSnapshot;
  };
  "export.result": {
    request_id: string;
    session: string | null;
    outcome: PanelOutcome;
  };
  "panel.notice": {
    session: string | null;
    message: string;
    tone: string;
  };
  "panel.setup": {
    entries: any[];
  };
  "feedback.open": {
    incident: string | null;
  };
  "feedback.context": {
    request_id: string;
    about: any[];
    target_label: string;
    fallback_email: string;
    preview_capture: any;
  };
  "feedback.result": {
    request_id: string;
    status: string;
    code: string;
    message: string;
  };
  "panel.navigate": {
    session: string | null;
    owner: string;
    intent: Record<string, any>;
  };
  "panel.failure": {
    message: string;
  };
}

type PanelOutboundEnvelope = {
  [K in keyof PanelOutboundMessages]: {
    type: K;
    payload: PanelOutboundMessages[K];
  };
}[keyof PanelOutboundMessages];

interface PanelNoticeAction {
  label: string;
  run: () => void;
}

interface PanelNoticeState {
  message: string;
  tone: string;
  action?: PanelNoticeAction | null;
}

interface PanelUIState {
  activeTab: string;
  tabVisit?: number;
  actionResult: PanelRequestResultPayload | null;
  viewResults: Record<string, PanelRequestResultPayload>;
  setupResults: Record<string, PanelRequestResultPayload>;
  queryResults: Record<string, PanelRequestResultPayload>;
  fileExportResults: Record<string, PanelRequestResultPayload>;
  exportResult: PanelRequestResultPayload | null;
  notice: PanelNoticeState | null;
  setupEntries?: any[];
  noModel?: boolean;
}

interface PanelState {
  section_aliases?: Record<string, string>;
  product?: string;
  version?: string;
  build?: { build: string; commit: string | null };
  session: string | null;
  revision: number | null;
  file_name?: string | null;
  edit_path?: any[];
  preferences?: PanelPreferencesSnapshot;
  sections: Record<string, PanelOutcome>;
  presentation_sequence?: number;
  ui: PanelUIState;
}

type PanelRequestMessage =
  | "action.invoke"
  | "view.invoke"
  | "query.invoke"
  | "setup.invoke"
  | "file_export.invoke"
  | "export.start"
  | "export.preflight"
  | "export.status"
  | "export.cancel"
  | "export.latest";

type PanelSendFn = <K extends keyof PanelInboundMessages>(
  type: K,
  payload: PanelInboundMessages[K]
) => void;

interface PanelRecord {
  id: string;
  values: Record<string, any>;
  [key: string]: any;
}

interface PanelTableRow {
  key: string;
  depth: number;
  tier: string;
  parent: string | null;
  heading?: boolean;
  record: PanelRecord;
  [key: string]: any;
}

interface PanelRequestHandlers {
  label?: string;
  onDone?: (outcome: PanelOutcome) => void;
  onFail?: (outcome: PanelOutcome) => void;
}

interface PanelRequestChannel {
  session: string | null;
  transport: PanelSendFn;
  label: string;
  message: PanelRequestMessage;
  slot: keyof PanelUIState;
  keyed: boolean;
  pending: string | null;
  action: string | null;
  handlers: PanelRequestHandlers | null;
  timer: number | null;
  unconfirmed: boolean;
  abandoned: PanelRequestResultPayload | null;
  nextId(label?: string): string;
  dispatch(id: string, action: string, params?: Record<string, any>): string;
  send(action: string, params?: Record<string, any>, label?: string): string;
  run(action: string, params?: Record<string, any>, handlers?: PanelRequestHandlers): string | false;
  watch(): void;
  stopWatching(): void;
  checkStatus(): boolean;
  busy(): boolean;
  matches(result: PanelRequestResultPayload | null | undefined, id?: string | null): boolean;
  consume(state: PanelState): PanelOutcome | null;
  reset(): void;
  abandon(): boolean;
}

interface PanelUnitNumberFormat {
  decimal: string;
  group: string;
  groupSizes: number[];
}

interface PanelUnitProfile {
  system: "SI" | "IP";
  numberFormat?: PanelUnitNumberFormat;
  dimensionFormat?: string;
}

interface PanelUnitField {
  quantity: string;
  label?: string;
  unit?: string;
  scope?: string;
  inputForm?: string;
  min?: number;
  max?: number;
  allowNegative?: boolean;
  allowZero?: boolean;
  allowBlank?: boolean;
}

interface PanelUnitFormatOptions {
  showUnit?: boolean;
  precision?: number;
  useGrouping?: boolean;
}

type PanelUnitParseResult =
  | { ok: true; value: number | null }
  | { ok: false; code: string; message: string };

interface PanelUnitPreferencesProfile {
  unitSystem: "SI" | "IP";
  dimensionFormats: Record<string, { SI: string; IP: string }>;
  numberFormat: PanelUnitNumberFormat;
}

interface PanelUnitPreferencesAPI {
  current(): PanelUnitPreferencesProfile;
  peek(): PanelUnitPreferencesProfile;
  dimensionFormat(scope: string, system: "SI" | "IP"): string;
  tableView(host: string): string | null;
  subscribe(listener: (profile: PanelUnitPreferencesProfile) => void): () => void;
  replace(snapshot: PanelPreferencesSnapshot | undefined, pending?: Record<string, any>): void;
  set(key: string, value: string | null, extra?: { scope?: string; system?: string }): void;
}

interface PanelSectionOptions {
  pane?: string;
  region?: "main" | "inspector" | "tools" | "actions";
  tier?: "tool" | "selection" | "record" | "ambient";
  order?: number;
  when?: (state: PanelState) => boolean | "hold";
  renderWhenHidden?: (state: PanelState) => boolean;
  onNavigate?: (root: HTMLElement, intent: Record<string, any>) => void;
  withoutModel?: boolean;
}

interface PanelSegmentSettingsSpec {
  title: string;
  order?: number;
  readOnly?: boolean;
  render: (root: HTMLElement, draft: any) => void;
  collect?: (draft: any) => any;
}

interface PanelSetupModelSectionOptions {
  order?: number;
  renderWhenHidden?: (state: PanelState) => boolean;
}

interface PanelSetupModelSectionEntry {
  id: string;
  order: number;
  registered: number;
  render: (root: HTMLElement, state: PanelState, send: PanelSendFn) => void;
  renderWhenHidden?: (state: PanelState) => boolean;
}

interface PanelExportSuggestionContext {
  active: boolean;
  visible: boolean;
  preflightPending: boolean;
}

interface PanelExportSuggestionOptions {
  order?: number;
  renderWhenHidden?: (state: PanelState) => boolean;
}

interface PanelExportSuggestionEntry {
  id: string;
  order: number;
  registered: number;
  render: (
    root: HTMLElement,
    state: PanelState,
    send: PanelSendFn,
    context: PanelExportSuggestionContext
  ) => void;
  renderWhenHidden?: (state: PanelState) => boolean;
}

interface PanelTableColumnAction {
  node: HTMLElement;
  persistent?: boolean;
}

interface PanelTableRowAction {
  id: string;
  label: string;
  icon: string;
  starts?: boolean;
  disabled?: boolean;
  unavailable?: string;
  pressed?: boolean;
}

interface PanelTableGroup {
  key: string;
  label: string;
  tone?: string;
  collapsed?: boolean;
  count?: number;
  [key: string]: any;
}

interface PanelTableCheck {
  state: (row: PanelTableRow) => boolean | "mixed" | null;
  toggle: (row: PanelTableRow, event: Event) => void;
  header: () => boolean | "mixed";
  toggleAll: (event: Event) => void;
  label: (row: PanelTableRow) => string;
  headerLabel?: (value: boolean | "mixed") => string;
  any: () => boolean;
}

interface PanelTableMarker {
  icon?: string;
  text?: string;
  tooltip: string;
}

interface PanelTableOptions {
  rows: PanelTableRow[];
  columns: Array<[string, string]>;
  value: (row: PanelTableRow, field: string) => any;
  empty: string;
  state?: PanelState;
  expanded?: Record<string, boolean>;
  tree?: boolean;
  tiers?: number;
  revealRowActions?: boolean;
  columnWidths?: Record<string, number>;
  columnMinWidths?: Record<string, number>;
  defaultWidths?: Record<string, number>;
  stickyWidths?: Record<string, number>;
  hiddenColumns?: Record<string, boolean>;
  visibleCount?: number;
  actionSlots?: number;
  disabled?: boolean;
  emptyAction?: { label: string; disabled?: boolean; run: () => void };
  header?: (th: HTMLTableCellElement, field: string) => void;
  headerActions?: (field: string) => PanelTableColumnAction[];
  group?: (row: PanelTableRow) => PanelTableGroup | null;
  toggleGroup?: (key: string) => void;
  rowHidden?: (row: PanelTableRow) => boolean;
  expandable?: (row: PanelTableRow) => boolean;
  mayToggle?: (row: PanelTableRow, opening: boolean) => boolean | void;
  inspect?: (row: PanelTableRow) => void;
  actions?: (row: PanelTableRow, state?: PanelState) => PanelTableRowAction[];
  action?: (row: PanelTableRow, item: PanelTableRowAction, node: HTMLElement) => void;
  actionsCell?: (td: HTMLTableCellElement, row: PanelTableRow) => void;
  selected?: (row: PanelTableRow) => boolean;
  flagged?: (row: PanelTableRow) => boolean;
  marker?: (row: PanelTableRow) => PanelTableMarker | null;
  cell?: (td: HTMLTableCellElement, row: PanelTableRow, field: string, text: any) => boolean;
  decorate?: (td: HTMLTableCellElement, row: PanelTableRow, field: string, text: any) => void;
  check?: PanelTableCheck;
  columnResize?: (field: string | null, width: number | null, source?: string) => void;
  columnResizeEnd?: (field: string | null, width: number | null) => void;
  painted?: () => void;
}

interface PanelRecordEditCell {
  owner: PanelRecordEditsController;
  row: PanelTableRow;
  field: string;
  baseline: any;
  current: any;
  submitted?: any;
  display: string;
  status: "clean" | "dirty" | "queued" | "pending" | "error";
  message: string;
  input: HTMLInputElement | HTMLSelectElement;
  error: HTMLElement;
  cancelButton?: HTMLButtonElement;
  startProfile?: PanelUnitProfile | null;
  requiresCancel?: boolean;
  disposed?: boolean;
  request?: string;
}

interface PanelRecordEditSelectOption {
  value: string;
  label: string;
  fill?: string;
}

interface PanelRecordEditsOptions {
  action: string;
  fields: string[];
  params?: Record<string, any>;
  rawValue?: (row: PanelTableRow, field: string) => any;
  eligible?: (row: PanelTableRow, field: string) => boolean;
  enabled?: (state: PanelState) => boolean;
  readOnly?: (cell: PanelRecordEditCell) => boolean;
  quantities?: Record<string, PanelUnitField>;
  numericFields?: string[];
  requiredFields?: string[];
  selectFields?: Record<string, Array<string | PanelRecordEditSelectOption>>;
  validate?: (field: string, value: any) => string;
  normalize?: (field: string, text: string) => any;
  same?: (a: any, b: any, field: string) => boolean;
  send?: (cell: PanelRecordEditCell) => { action: string; params: Record<string, any> };
  label?: (row: PanelTableRow, field: string, cell: PanelRecordEditCell) => string;
  recordLabel?: string;
  fieldAttribute?: string;
  presentation?: "overlay" | "inline";
  statusText?: (cell: PanelRecordEditCell) => string;
  textInputs?: boolean;
  navigateOnCommit?: boolean;
  cancelControl?: boolean;
  placeholder?: (row: PanelTableRow, field: string) => string;
  refusalText?: (outcome: PanelOutcome) => string | null;
}

interface PanelRecordEditsController {
  params: Record<string, any>;
  validate?: (field: string, value: any) => string;
  normalizeValue?: (field: string, text: string) => any;
  sameValues: (a: any, b: any, field: string) => boolean;
  readOnly?: (cell: PanelRecordEditCell) => boolean;
  quantities: Record<string, PanelUnitField>;
  featureEnabled: (state: PanelState) => boolean;
  rawValue: (row: PanelTableRow, field: string) => any;
  eligible: (row: PanelTableRow, field: string) => boolean;
  requestFor?: (cell: PanelRecordEditCell) => { action: string; params: Record<string, any> };
  label?: (row: PanelTableRow, field: string, cell: PanelRecordEditCell) => string;
  statusText?: (cell: PanelRecordEditCell) => string;
  inline: boolean;
  textInputs: boolean;
  navigateOnCommit: boolean;
  cancelControl: boolean;
  placeholder?: (row: PanelTableRow, field: string) => string;
  refusalText: (outcome: PanelOutcome) => string | null;
  requiredFields: string[];
  notice: (message: string) => void;
  action: string;
  fields: string[];
  fieldAttribute: string;
  recordLabel: string;
  requests: PanelRequestChannel;
  selectFields: Record<string, Array<string | PanelRecordEditSelectOption>>;
  numericFields: string[];
  cells: Record<string, PanelRecordEditCell>;
  queue: PanelRecordEditCell[];
  pending: PanelRecordEditCell | null;
  batchPending?: boolean;
  enabled: boolean;
  disposed: boolean;
  unsubscribePreferences: (() => void) | null;
  profile(field: string, supplied?: PanelUnitProfile | null): PanelUnitProfile;
  display(field: string, value: any): string;
  copyText(field: string, value: any): string;
  normalize(field: string, rawValue: any, options?: { canonical?: boolean; profile?: PanelUnitProfile | null }): any;
  validationError(field: string, value: any): string;
  isReadOnly(cell: PanelRecordEditCell): boolean;
  cancel(cell: PanelRecordEditCell): void;
  cancelAll(): void;
  commit(cell: PanelRecordEditCell): void;
  changeFor(cell: PanelRecordEditCell, value: any): {
    id: string;
    values: Record<string, any>;
    expected_values: Record<string, any>;
  };
  flush(): void;
  refresh(rows: PanelTableRow[], state: PanelState): void;
  render(td: HTMLTableCellElement, row: PanelTableRow, field: string): boolean;
  dispose(): void;
}

interface PanelFloatingNoticeElement extends HTMLElement {
  show(message: string, options?: { tone?: string; action?: PanelNoticeAction | null; persistent?: boolean }): void;
  clear(): void;
}

interface PanelElement extends HTMLElement {
  _table?: any;
  _checkTooltip?: () => void;
}

interface PanelDialogElement extends HTMLDialogElement {
  modalOrder?: number;
  closeModal?: () => void;
}

interface PhComposerUITypedModules {
  dom: {
    element<K extends keyof HTMLElementTagNameMap>(
      tag: K,
      className?: string,
      text?: string
    ): HTMLElementTagNameMap[K];
    element(tag: string, className?: string, text?: string): HTMLElement;
    svg(tag: string, attrs?: Record<string, string | number>, text?: string): SVGElement;
    button(label: string, handler?: (event: MouseEvent) => void, disabled?: boolean): HTMLButtonElement;
    option(value: string, text: string): HTMLOptionElement;
    tooltip<T extends HTMLElement>(node: T, text?: string | null): T;
    symbolText<T extends HTMLElement>(node: T, text: string): T;
    titleCase(value: string | null | undefined): string;
    number(value: number, factor?: boolean): string;
    blank(value: any): boolean;
    compareText(a: any, b: any): number;
    propertyRow(label: string, value: any, unit?: string, prefix?: string): HTMLDivElement;
    memoPaint(owner: any, key: string, inputs: any, paint?: () => void): boolean;
    focusKeeper(
      root: HTMLElement,
      options?: {
        isBusy?: () => boolean;
        match?: (node: Element) => boolean;
        keyOf?: (node: Element) => string | null;
        find?: (key: string) => Element | null;
        fallback?: (key: string | null, node: Element) => string | Element | null;
      }
    ): {
      capture(): boolean;
      restore(): boolean;
      preserve(fn?: () => void): void;
      clear(): void;
    };
    pulse(node: HTMLElement | null): Animation[] | null;
    chipInk(hex: string): string;
    paintChip(node: HTMLElement, hex: string): void;
  };
  icons: {
    names: string[];
    has(name: string): boolean;
    svgIcon(name: string, size: number): string;
    setSvgIcon<T extends HTMLElement>(node: T, name: string, size: number): T;
    glyph(kind: string): HTMLSpanElement;
    iconButton(label: string, icon: string, handler?: (event: MouseEvent) => void): HTMLButtonElement;
    paintIconButton(node: HTMLButtonElement, label: string, icon?: string): HTMLButtonElement;
    ROW_CHEVRON: string;
  };
  overlay: {
    Bubble: any;
    ActionMenu: any;
    floatingNotice(host: HTMLElement): PanelFloatingNoticeElement;
    actionRow(actions?: any[]): HTMLElement;
    formDialog: any;
    onModalChange(listener: () => void): () => void;
    helpButton(topic: string, label?: string): HTMLButtonElement;
    reasonButton(reason: string): HTMLButtonElement;
    attachTooltip(root: HTMLElement): void;
    openingFrame(control: Element): () => boolean;
    placeNear(node: HTMLElement, target: HTMLElement): void;
    placeCellError(td: HTMLElement): void;
    BUBBLE: Record<string, any>;
    SUCCESS_MS: number;
  };
  view_controls: {
    ViewControls: any;
    groupToggle(onClick: () => void): { node?: HTMLTableRowElement; button: HTMLButtonElement; [key: string]: any };
    paintGroupToggle(heading: any, group: PanelTableGroup): void;
  };
  workspace: PhComposerUITypedModules["dom"] &
    Omit<PhComposerUITypedModules["icons"], "names" | "has" | "ROW_CHEVRON"> &
    Omit<PhComposerUITypedModules["overlay"], "BUBBLE" | "SUCCESS_MS"> & {
      pageHeader: any;
      dimensionRule: any;
      dimensionValue: any;
      inlineDimension: any;
      contributeTable: any;
      composeTable: any;
    };
  table_views: {
    register(hostId: string, view: any): () => void;
    heading(hostId: string, contribution: any): () => void;
    host(hostId: string): {
      views(state: PanelState): any[];
      headings(): any[];
    };
    unhosted(): string[];
  };
  feedback: {
    FeedbackDialog: new (send: PanelSendFn) => {
      dialog: PanelDialogElement;
      open(tab: string, incident?: string | null, label?: string): void;
      context(payload: PanelOutboundMessages["feedback.context"]): void;
      result(payload: PanelOutboundMessages["feedback.result"]): string | null;
    };
  };
  length_expression: {
    parseLengthExpression(
      text: string,
      context: { defaultUnit?: string; numberFormat?: PanelUnitNumberFormat }
    ): { metres?: number; error?: string; data?: any };
    defaultLengthUnit(context: { defaultUnit?: string }): string;
  };
  unit_numbers: {
    isSpaceGroup(group: string): boolean;
    normalizeNumberFormat(numberFormat?: Partial<PanelUnitNumberFormat>): PanelUnitNumberFormat;
    deriveNumberFormat(locale?: string, sketchupDecimal?: string): PanelUnitNumberFormat;
    parseRegionalNumber(
      text: string,
      format: PanelUnitNumberFormat
    ): { ok: true; value: number } | { ok: false; code: string };
  };
  unit_tables: {
    METRES_PER_FOOT: number;
    METRES_PER_INCH: number;
    MAX_INPUT_LENGTH: number;
    SPACE_GROUPS: RegExp;
    LENGTH_UNITS: Record<string, { metres: number; aliases: string[] }>;
    LENGTH_UNIT_LIST: string;
    QUANTITIES: Record<string, any>;
    DIMENSION_FORMATS: any[];
    DIMENSION_BY_ID: Record<string, any>;
    normalizeAlias(text: string): string;
    classifyUnit(text: string, quantityId: string): { unit?: string; wrongLabel?: string };
    toBase(value: number, field: PanelUnitField, definition: any): number;
    fromBase(value: number, field: PanelUnitField, definition: any): number;
    baseToUnit(base: number, definition: any, system: "SI" | "IP"): number;
    unitToBase(value: number, definition: any, system: "SI" | "IP"): number;
    displayValue(value: number, field: PanelUnitField, system: "SI" | "IP"): number;
    errorResult(code: string, message: string): { ok: false; code: string; message: string };
    titleCase(text: string): string;
    MESSAGES: Record<string, string>;
    numberFormatMessage(format: PanelUnitNumberFormat): string;
    malformedLengthMessage(defaultUnit?: string): string;
    codeError(code: string, definition: any, settings: any): { ok: false; code: string; message: string };
    unknownUnitError(text: string, definition: any): { ok: false; code: string; message: string };
  };
  unit_preferences: PanelUnitPreferencesAPI;
  request: {
    channel(
      session: string | null,
      send: PanelSendFn,
      label: string,
      message?: PanelRequestMessage
    ): PanelRequestChannel;
    RECOVERY_MS: number;
    onUnconfirmed(listener: (channel: PanelRequestChannel) => void): () => void;
  };
  snapshot: {
    section(state: PanelState | null | undefined, name: string): PanelOutcome | null;
    value(state: PanelState | null | undefined, name: string): any;
    actionResult(state: PanelState | null | undefined): PanelRequestResultPayload | null | undefined;
    message(item: { message_parts?: PanelMessagePart[]; message?: string }, fallback?: string): string;
    complaint(outcome: PanelOutcome, fallback: string): string | null;
    applySectionChanges(
      previous: Record<string, PanelOutcome>,
      changed: Record<string, PanelOutcome>,
      splices?: Record<string, PanelRowSplice>,
      revision?: number
    ): Record<string, PanelOutcome> | null;
    keepsValue(
      previous: PanelState | null | undefined,
      current: PanelState | null | undefined,
      name: string
    ): boolean;
  };
  units: {
    preferences?: PanelUnitPreferencesAPI;
    quantities: Record<string, any>;
    dimensionFormats: any[];
    dimensionDefaults: { SI: string; IP: string };
    deriveNumberFormat(locale?: string, sketchupDecimal?: string): PanelUnitNumberFormat;
    toDisplay(value: number, field: PanelUnitField, system: "SI" | "IP"): number;
    parse(
      text: string | null | undefined,
      field: PanelUnitField,
      context?: { defaultUnit?: string; numberFormat?: PanelUnitNumberFormat }
    ): PanelUnitParseResult;
    format(
      value: any,
      field: PanelUnitField,
      profile?: PanelUnitProfile | PanelUnitPreferencesProfile | null,
      options?: PanelUnitFormatOptions
    ): string;
    formatEdit(
      value: any,
      field: PanelUnitField,
      profile?: PanelUnitProfile | PanelUnitPreferencesProfile | null,
      options?: PanelUnitFormatOptions
    ): string;
    formatExact(
      value: any,
      field: PanelUnitField,
      settings?: PanelUnitProfile | PanelUnitPreferencesProfile | null,
      options?: PanelUnitFormatOptions
    ): string;
    profile(
      field: PanelUnitField | null | undefined,
      preferences?: PanelUnitProfile | PanelUnitPreferencesProfile | null
    ): PanelUnitProfile;
    displayUnit(
      field: PanelUnitField,
      settings?: PanelUnitProfile | PanelUnitPreferencesProfile | null
    ): string;
    parseContext(
      field: PanelUnitField,
      settings?: PanelUnitProfile | PanelUnitPreferencesProfile | null
    ): { defaultUnit: string; numberFormat?: PanelUnitNumberFormat };
    inputForms(field: PanelUnitField): any[];
    defaultInputForm(
      field: PanelUnitField,
      settings?: PanelUnitProfile | PanelUnitPreferencesProfile | null
    ): string | null;
    header(
      label: string,
      field: PanelUnitField,
      settings?: PanelUnitProfile | PanelUnitPreferencesProfile | null
    ): string;
    formatParts(
      parts: PanelMessagePart[] | null | undefined,
      fallback?: string,
      settings?: PanelUnitProfile | PanelUnitPreferencesProfile | null
    ): string;
  };
  table: {
    table(root: HTMLElement, records: PanelRecord[], options: PanelTableOptions, retainCells?: boolean): void;
    orientNarrow(root: HTMLElement): void;
    STICKY_WIDTHS: Record<string, number>;
  };
  record_edits: {
    new (
      session: string | null,
      send: PanelSendFn,
      notice: ((message: string) => void) | null | undefined,
      options: PanelRecordEditsOptions
    ): PanelRecordEditsController;
    normalizationError(value: any): string;
  };
  panel: {
    receive(envelope: PanelOutboundEnvelope): void;
    section(name: string, renderFunction: (root: HTMLElement, state: PanelState, send: PanelSendFn) => void,
      options?: PanelSectionOptions): void;
    region(paneName: string, name: string): HTMLElement;
    inspectorHeld(paneName: string): boolean;
    ready(): void;
    state: PanelState;
    showTab(name: string): void;
    navigate(name: string, intent?: Record<string, any>): boolean;
    openFeedback(incident?: string | null): void;
    send: PanelSendFn;
    setPreference(key: string, value: string, extra?: { scope?: string; system?: string }): string;
    repaint(): void;
    notify(message: string, tone?: string, action?: PanelNoticeAction | null): void;
    withdraw(message: string): void;
    outcomeText(
      translate: (payload: PanelRequestResultPayload) => string | null | undefined,
      options?: { owner?: string }
    ): () => void;
    reportRenderFailure(name: string, error: any): void;
    segmentSettingsSection(namespace: string, spec: PanelSegmentSettingsSpec): void;
    segmentSettingsSections(): Array<PanelSegmentSettingsSpec & { namespace: string }>;
    setupModelSection(
      id: string,
      renderFunction: (root: HTMLElement, state: PanelState, send: PanelSendFn) => void,
      options?: PanelSetupModelSectionOptions
    ): void;
    setupModelSections(): PanelSetupModelSectionEntry[];
    exportSuggestion(
      id: string,
      renderFunction: (
        root: HTMLElement,
        state: PanelState,
        send: PanelSendFn,
        context: PanelExportSuggestionContext
      ) => void,
      options?: PanelExportSuggestionOptions
    ): void;
    exportSuggestions(): PanelExportSuggestionEntry[];
    navigationGuard(
      name: string,
      guard: (tab: string) => string | null,
      refused?: () => void
    ): void;
    workedOn(prefix: string, tab: string): void;
    tabFor(owner: string): { tab: string; label: string } | null;
  };
}
