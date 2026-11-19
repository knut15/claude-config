// Renders every React Native case/state from design.config.cjs with a project fixture and checks
// accessibility basics that hold without a device: every accessible element has a role and a name,
// text keeps font scaling, and explicitly sized touch targets meet the minimum (or use hitSlop).
// Copy to tests/design/design-states.test.tsx next to design.fixtures.tsx.
// Layout, clipping and visual appearance need a simulator/device (see references/react-native.md).
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { render, screen } from '@testing-library/react-native';
import { StyleSheet } from 'react-native';
import { fixtures } from './design.fixtures';

const require = createRequire(join(process.cwd(), 'package.json'));
const { expandCases, loadConfig } = require('./design-cases.cjs');
const config = loadConfig();
const minTarget: number = config.reactNative?.minTouchTarget ?? 24; // WCAG 2.2 AA target size

type Node = { type: string; props: Record<string, any>; children: (Node | string)[] | null };

function nodes(tree: Node | Node[] | null): Node[] {
  if (!tree) return [];
  const list = Array.isArray(tree) ? tree : [tree];
  return list.flatMap(n => [n, ...nodes((n.children ?? []).filter((c): c is Node => typeof c !== 'string'))]);
}

function text(node: Node): string {
  return (node.children ?? []).map(c => (typeof c === 'string' ? c : text(c))).join('');
}

// Screen readers name a grouped (accessible) element from its descendants' text and labels.
function descendantName(node: Node): string {
  return (node.children ?? [])
    .map(c => (typeof c === 'string' ? c : c.props['aria-label'] ?? c.props.accessibilityLabel ?? descendantName(c)))
    .join(' ').trim();
}

for (const c of expandCases(config)) {
  test(c.title, async () => {
    const fixture = fixtures[c.id]?.[c.state];
    if (!fixture) throw new Error(`Missing fixture for ${c.id} state ${c.state} in design.fixtures.tsx`);
    await render(fixture.render());
    const all = nodes(screen.toJSON() as Node | Node[] | null);
    expect(all.length).toBeGreaterThan(0);

    const problems: string[] = [];
    for (const n of all) {
      const p = n.props;
      if (p.accessible === true && !p.accessibilityElementsHidden) {
        const role = p.role ?? p.accessibilityRole;
        const name = p['aria-label'] ?? p.accessibilityLabel ?? descendantName(n);
        if (!role) problems.push(`accessible ${n.type} without role (${name || 'no name'})`);
        if (!name) problems.push(`accessible ${n.type} with role ${role ?? '?'} has no accessible name`);
        const style = StyleSheet.flatten(p.style) ?? {};
        const small = ['width', 'height'].some(k => typeof style[k] === 'number' && style[k] < minTarget);
        if (small && !p.hitSlop) problems.push(`touch target smaller than ${minTarget}pt without hitSlop: ${name || n.type}`);
      }
      if (n.type === 'Text' && p.allowFontScaling === false) problems.push(`Text disables font scaling: "${text(n).slice(0, 40)}"`);
    }
    expect(problems).toEqual([]);

    // State-specific expectations owned by the project (e.g. disabled state exposes accessibilityState).
    await fixture.expect?.(screen);
  });
}
