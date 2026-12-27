import { ThemeTokens } from '../common/ThemeTokens';
import { T3AppStore } from '../store/T3AppStore';

export interface MermaidFlowNode {
  id: string;
  label: string;
  shape: string;
  level: number;
  order: number;
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface MermaidFlowEdge {
  from: string;
  to: string;
  label: string;
  x1: number;
  y1: number;
  x2: number;
  y2: number;
}

export interface MermaidFlowDiagram {
  direction: string;
  nodes: MermaidFlowNode[];
  edges: MermaidFlowEdge[];
  width: number;
  height: number;
}

export interface MermaidSeqParticipant {
  id: string;
  label: string;
  x: number;
  width: number;
  lifeline: number;
}

export interface MermaidSeqMessage {
  from: string;
  to: string;
  text: string;
  dashed: boolean;
  y: number;
  x1: number;
  x2: number;
}

export interface MermaidSeqDiagram {
  participants: MermaidSeqParticipant[];
  messages: MermaidSeqMessage[];
  width: number;
  height: number;
}

interface RawNode {
  id: string;
  label: string;
  shape: string;
}

interface RawEdge {
  from: string;
  to: string;
  label: string;
}

interface RawSeqMsg {
  from: string;
  to: string;
  text: string;
  dashed: boolean;
}

const FLOW_HEADER = /^(?:flowchart|graph)\s+(TD|TB|LR)\b/i;
const FLOW_ARROW = /(-{2,3}>|==>|-\.->|---)/;
const FLOW_NODE = /^([A-Za-z0-9_]+)\s*(?:\[(.*)\]|\(\((.*)\)\)|\((.*)\)|\{(.*)\})?$/;
const FLOW_UNSUPPORTED = /^(?:subgraph|end|classDef|class\s|style\s|linkStyle|click\s|direction\s)/i;
const SEQ_PARTICIPANT = /^participant\s+([A-Za-z0-9_]+)(?:\s+as\s+(.+))?$/i;
const SEQ_MESSAGE = /^([A-Za-z0-9_]+)\s*(-->>|->>|-->|->)\s*([A-Za-z0-9_]+)\s*:\s*(.*)$/;

const NODE_W = 128;
const NODE_H = 48;
const GAP_X = 24;
const GAP_Y = 58;

function parseFlowNode(raw: string): RawNode | null {
  const txt = raw.trim();
  const match = FLOW_NODE.exec(txt);
  if (match === null) {
    return null;
  }
  const id = match[1];
  const shape = match[2] !== undefined ? 'rect'
    : match[3] !== undefined ? 'circle'
      : match[4] !== undefined ? 'round'
        : match[5] !== undefined ? 'diamond' : 'rect';
  const rawLabel = match[2] ?? match[3] ?? match[4] ?? match[5] ?? '';
  const label = rawLabel.replace(/^"|"$/g, '').trim();
  return { id, label, shape };
}

export function parseMermaidFlow(source: string): MermaidFlowDiagram | null {
  const rawLines = source.replace(/\r\n?/g, '\n').split('\n');
  const lines: string[] = [];
  for (let i = 0; i < rawLines.length; i++) {
    const trimmed = rawLines[i].trim();
    if (trimmed.length > 0 && !trimmed.startsWith('%%')) {
      lines.push(trimmed);
    }
  }
  if (lines.length === 0) {
    return null;
  }
  const header = FLOW_HEADER.exec(lines[0]);
  if (header === null) {
    return null;
  }
  const direction = header[1].toUpperCase() === 'LR' ? 'LR' : 'TD';

  const order: string[] = [];
  const labelOf: Record<string, string> = {};
  const shapeOf: Record<string, string> = {};
  const edges: RawEdge[] = [];

  const remember = (node: RawNode): void => {
    if (labelOf[node.id] === undefined) {
      order.push(node.id);
    }
    if (node.label.length > 0) {
      labelOf[node.id] = node.label;
    } else if (labelOf[node.id] === undefined) {
      labelOf[node.id] = node.id;
    }
    if (node.shape !== 'rect' || shapeOf[node.id] === undefined) {
      shapeOf[node.id] = node.shape;
    }
  };

  for (let i = 1; i < lines.length; i++) {
    const line = lines[i];
    if (FLOW_UNSUPPORTED.test(line)) {
      return null;
    }
    const parts = line.split(FLOW_ARROW);
    if (parts.length === 1) {
      const single = parseFlowNode(line);
      if (single === null) {
        return null;
      }
      remember(single);
      continue;
    }
    let prev = parseFlowNode(parts[0] ?? '');
    if (prev === null) {
      return null;
    }
    remember(prev);
    for (let p = 1; p + 1 < parts.length; p += 2) {
      let tail = (parts[p + 1] ?? '').trim();
      let label = '';
      const labelled = /^\|([^|]*)\|\s*(.*)$/.exec(tail);
      if (labelled !== null) {
        label = labelled[1].trim();
        tail = labelled[2];
      }
      const next = parseFlowNode(tail);
      if (next === null) {
        return null;
      }
      remember(next);
      edges.push({ from: prev.id, to: next.id, label });
      prev = next;
    }
  }
  if (order.length === 0) {
    return null;
  }

  // BFS level layout
  const level: Record<string, number> = {};
  const incoming: Record<string, number> = {};
  for (let i = 0; i < order.length; i++) {
    incoming[order[i]] = 0;
  }
  for (let i = 0; i < edges.length; i++) {
    const e = edges[i];
    if (e.from !== e.to && incoming[e.to] !== undefined) {
      incoming[e.to] += 1;
    }
  }
  const queue: string[] = [];
  for (let i = 0; i < order.length; i++) {
    if (incoming[order[i]] === 0) {
      queue.push(order[i]);
    }
  }
  if (queue.length === 0) {
    queue.push(order[0]);
  }
  for (let i = 0; i < queue.length; i++) {
    level[queue[i]] = 0;
  }
  for (let head = 0; head < queue.length; head++) {
    const cur = queue[head];
    for (let i = 0; i < edges.length; i++) {
      const e = edges[i];
      if (e.from !== cur || level[e.to] !== undefined) {
        continue;
      }
      level[e.to] = level[cur] + 1;
      queue.push(e.to);
    }
  }
  for (let i = 0; i < order.length; i++) {
    if (level[order[i]] === undefined) {
      level[order[i]] = 0;
    }
  }

  const perLevel: Record<number, number> = {};
  const nodes: MermaidFlowNode[] = [];
  let maxLevel = 0;
  let maxSlot = 0;
  for (let i = 0; i < order.length; i++) {
    const id = order[i];
    const lv = level[id];
    const slot = perLevel[lv] ?? 0;
    perLevel[lv] = slot + 1;
    if (lv > maxLevel) {
      maxLevel = lv;
    }
    if (slot + 1 > maxSlot) {
      maxSlot = slot + 1;
    }
    const nx = direction === 'LR' ? 16 + lv * (NODE_W + GAP_X + 16) : 16 + slot * (NODE_W + GAP_X);
    const ny = direction === 'LR' ? 16 + slot * (NODE_H + 24) : 16 + lv * (NODE_H + GAP_Y);
    nodes.push({
      id,
      label: labelOf[id],
      shape: shapeOf[id] ?? 'rect',
      level: lv,
      order: slot,
      x: nx,
      y: ny,
      width: NODE_W,
      height: NODE_H
    });
  }

  const byId: Record<string, MermaidFlowNode> = {};
  for (let i = 0; i < nodes.length; i++) {
    byId[nodes[i].id] = nodes[i];
  }
  const renderedEdges: MermaidFlowEdge[] = [];
  for (let i = 0; i < edges.length; i++) {
    const e = edges[i];
    const from = byId[e.from];
    const to = byId[e.to];
    if (from === undefined || to === undefined) {
      continue;
    }
    if (direction === 'LR') {
      renderedEdges.push({
        from: e.from,
        to: e.to,
        label: e.label,
        x1: from.x + from.width,
        y1: from.y + from.height / 2,
        x2: to.x,
        y2: to.y + to.height / 2
      });
    } else {
      renderedEdges.push({
        from: e.from,
        to: e.to,
        label: e.label,
        x1: from.x + from.width / 2,
        y1: from.y + from.height,
        x2: to.x + to.width / 2,
        y2: to.y
      });
    }
  }

  const width = direction === 'LR'
    ? (maxLevel + 1) * (NODE_W + GAP_X + 16) + 16
    : maxSlot * (NODE_W + GAP_X) + 16;
  const height = direction === 'LR'
    ? maxSlot * (NODE_H + 24) + 16
    : (maxLevel + 1) * (NODE_H + GAP_Y) + 16;

  return { direction, nodes, edges: renderedEdges, width, height };
}

export function parseMermaidSequence(source: string): MermaidSeqDiagram | null {
  const rawLines = source.replace(/\r\n?/g, '\n').split('\n');
  const lines: string[] = [];
  for (let i = 0; i < rawLines.length; i++) {
    const trimmed = rawLines[i].trim();
    if (trimmed.length > 0 && !trimmed.startsWith('%%')) {
      lines.push(trimmed);
    }
  }
  if (lines.length < 2 || !/^sequenceDiagram\b/i.test(lines[0])) {
    return null;
  }

  const order: string[] = [];
  const labels: Record<string, string> = {};
  const messages: RawSeqMsg[] = [];
  const remember = (id: string, label: string = ''): void => {
    if (labels[id] === undefined) {
      order.push(id);
    }
    if (label.length > 0) {
      labels[id] = label;
    } else if (labels[id] === undefined) {
      labels[id] = id;
    }
  };

  for (let i = 1; i < lines.length; i++) {
    const pMatch = SEQ_PARTICIPANT.exec(lines[i]);
    if (pMatch !== null) {
      remember(pMatch[1], (pMatch[2] ?? '').trim());
      continue;
    }
    const mMatch = SEQ_MESSAGE.exec(lines[i]);
    if (mMatch !== null) {
      remember(mMatch[1]);
      remember(mMatch[3]);
      messages.push({
        from: mMatch[1],
        to: mMatch[3],
        text: mMatch[4].trim(),
        dashed: mMatch[2].startsWith('--')
      });
      continue;
    }
    return null;
  }
  if (messages.length === 0) {
    return null;
  }

  const participants: MermaidSeqParticipant[] = [];
  const byId: Record<string, MermaidSeqParticipant> = {};
  for (let i = 0; i < order.length; i++) {
    const x = 16 + i * 144;
    const p: MermaidSeqParticipant = {
      id: order[i],
      label: labels[order[i]],
      x,
      width: 116,
      lifeline: x + 58
    };
    participants.push(p);
    byId[p.id] = p;
  }

  const renderedMsgs: MermaidSeqMessage[] = [];
  for (let i = 0; i < messages.length; i++) {
    const m = messages[i];
    renderedMsgs.push({
      from: m.from,
      to: m.to,
      text: m.text,
      dashed: m.dashed,
      y: 84 + i * 52,
      x1: byId[m.from].lifeline,
      x2: byId[m.to].lifeline
    });
  }

  return {
    participants,
    messages: renderedMsgs,
    width: 16 + order.length * 144,
    height: 84 + messages.length * 52 + 32
  };
}

export function canRenderNativeMermaid(source: string): boolean {
  return parseMermaidFlow(source) !== null || parseMermaidSequence(source) !== null;
}

/**
 * Native ArkUI Mermaid Flowchart & Sequence Diagram renderer (zero WebView overhead).
 */
@ComponentV2
export struct MermaidView {
  @Param source: string = '';
  @Param store: T3AppStore = T3AppStore.instance();

  private nodeRadius(node: MermaidFlowNode): number {
    if (node.shape === 'circle') {
      return node.height / 2;
    }
    if (node.shape === 'diamond') {
      return 6;
    }
    if (node.shape === 'round') {
      return 16;
    }
    return 10;
  }

  @Computed
  get flowDiagram(): MermaidFlowDiagram | null {
    return parseMermaidFlow(this.source);
  }

  @Computed
  get seqDiagram(): MermaidSeqDiagram | null {
    return this.flowDiagram !== null ? null : parseMermaidSequence(this.source);
  }

  build() {
    Scroll() {
      Column() {
        if (this.flowDiagram !== null) {
          this.flowDiagramView()
        } else if (this.seqDiagram !== null) {
          this.sequenceDiagramView()
        }
      }
      .padding(8)
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Auto)
    .width('100%')
  }

  @Builder
  private flowDiagramView() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(this.flowDiagram!.edges, (edge: MermaidFlowEdge, index: number) => {
        Line()
          .startPoint([edge.x1, edge.y1])
          .endPoint([edge.x2, edge.y2])
          .stroke(ThemeTokens.textTertiary(this.store.isDark))
          .strokeWidth(1.5)
          .width(this.flowDiagram!.width)
          .height(this.flowDiagram!.height)

        Text(this.flowDiagram!.direction === 'LR' ? '▸' : '▾')
          .fontSize(12)
          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          .position({
            x: this.flowDiagram!.direction === 'LR' ? edge.x2 - 11 : edge.x2 - 5,
            y: this.flowDiagram!.direction === 'LR' ? edge.y2 - 8 : edge.y2 - 13
          })

        if (edge.label.length > 0) {
          Text(edge.label)
            .fontSize(10.5)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
            .position({ x: (edge.x1 + edge.x2) / 2 - 22, y: (edge.y1 + edge.y2) / 2 - 9 })
        }
      }, (edge: MermaidFlowEdge, index: number) => `${edge.from}_${edge.to}_${index}`)

      ForEach(this.flowDiagram!.nodes, (node: MermaidFlowNode) => {
        Column() {
          Text(node.label)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
        }
        .width(node.width)
        .height(node.height)
        .padding(6)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({
          width: 1,
          color: node.shape === 'diamond'
            ? ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent)
            : ThemeTokens.borderColor(this.store.isDark)
        })
        .borderRadius(this.nodeRadius(node))
        .position({ x: node.x, y: node.y })
      }, (node: MermaidFlowNode) => node.id)
    }
    .width(this.flowDiagram!.width)
    .height(this.flowDiagram!.height)
  }

  @Builder
  private sequenceDiagramView() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(this.seqDiagram!.participants, (p: MermaidSeqParticipant) => {
        Line()
          .startPoint([p.lifeline, 54])
          .endPoint([p.lifeline, this.seqDiagram!.height - 16])
          .stroke(ThemeTokens.borderColor(this.store.isDark))
          .strokeWidth(1)
          .strokeDashArray([4, 4])
          .width(this.seqDiagram!.width)
          .height(this.seqDiagram!.height)

        Column() {
          Text(p.label)
            .fontSize(12)
            .fontWeight(600)
            .fontColor(ThemeTokens.textPrimary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width(p.width)
        .height(38)
        .padding({ left: 6, right: 6 })
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
        .border({ width: 1, color: ThemeTokens.accentColor(this.store.isDark, this.store.settings.accent) })
        .borderRadius(10)
        .position({ x: p.x, y: 12 })
      }, (p: MermaidSeqParticipant) => p.id)

      ForEach(this.seqDiagram!.messages, (m: MermaidSeqMessage, idx: number) => {
        Line()
          .startPoint([m.x1, m.y])
          .endPoint([m.x2, m.y])
          .stroke(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          .strokeWidth(1.5)
          .strokeDashArray(m.dashed ? [5, 3] : [])
          .width(this.seqDiagram!.width)
          .height(this.seqDiagram!.height)

        Text(m.x2 >= m.x1 ? '▸' : '◂')
          .fontSize(12)
          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          .position({ x: m.x2 >= m.x1 ? m.x2 - 10 : m.x2 + 1, y: m.y - 8 })

        if (m.text.length > 0) {
          Text(m.text)
            .fontSize(11)
            .fontColor(ThemeTokens.textSecondary(this.store.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: Math.max(80, Math.abs(m.x2 - m.x1) - 16) })
            .position({ x: Math.min(m.x1, m.x2) + 8, y: m.y - 18 })
        }
      }, (_m: MermaidSeqMessage, idx: number) => `seq_${idx}`)
    }
    .width(this.seqDiagram!.width)
    .height(this.seqDiagram!.height)
  }
}
