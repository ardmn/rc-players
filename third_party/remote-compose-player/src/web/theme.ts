import { Theme } from '../core/operations/DataOperations';

export type ThemeChoice = 'light' | 'dark' | 'auto';

/** The document theme for a host's choice; `auto` follows the browser. */
export function resolveTheme(choice: ThemeChoice): number {
    if (choice === 'light') return Theme.LIGHT;
    if (choice === 'dark') return Theme.DARK;
    return window.matchMedia?.('(prefers-color-scheme: dark)').matches ? Theme.DARK : Theme.LIGHT;
}
