import { useI18n } from 'vue-i18n';
import { useHelpCommands } from '../useHelpCommands';
import { SHORTCUT_KEYS } from 'dashboard/components/widgets/modal/constants';

vi.mock('vue-i18n');

describe('useHelpCommands', () => {
  beforeEach(() => {
    useI18n.mockReturnValue({ t: key => key });
  });

  it('keeps the help page local without a remote documentation command', () => {
    expect(
      useHelpCommands().helpCommands.value.some(item => item.id === 'read_docs')
    ).toBe(false);
  });

  it('lists every keyboard shortcut under a help page with the ? prefix', () => {
    const { helpCommands } = useHelpCommands();
    const [page, ...shortcuts] = helpCommands.value;

    expect(page).toEqual(
      expect.objectContaining({ id: 'keyboard_shortcuts', page: true })
    );
    expect(shortcuts).toHaveLength(SHORTCUT_KEYS.length);
    expect(shortcuts[0]).toEqual(
      expect.objectContaining({
        parent: 'keyboard_shortcuts',
        prefix: '?',
        searchFromRoot: false,
        title: 'KEYBOARD_SHORTCUTS.TITLE.OPEN_CONVERSATION',
      })
    );
    expect(shortcuts[0].shortcut.map(keys => keys.at(-1))).toEqual(['J', 'K']);
  });
});
