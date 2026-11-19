import { fireEvent } from '@testing-library/react-native';
import { PrimaryButton } from '../../src/ui/PrimaryButton';

type Fixture = { render: () => React.ReactElement; expect?: (screen: any) => void | Promise<void> };
const onPress = jest.fn();

export const fixtures: Record<string, Record<string, Fixture>> = {
  'primary-button': {
    default: {
      render: () => <PrimaryButton label="주문하기" onPress={onPress} />,
      expect: async s => { onPress.mockClear(); await fireEvent.press(s.getByRole('button', { name: '주문하기' })); expect(onPress).toHaveBeenCalledTimes(1); },
    },
    disabled: {
      render: () => <PrimaryButton label="주문하기" disabled onPress={onPress} />,
      expect: async s => {
        const button = s.getByRole('button', { name: '주문하기' });
        expect(button).toBeDisabled();
        onPress.mockClear(); await fireEvent.press(button); expect(onPress).not.toHaveBeenCalled();
      },
    },
    loading: {
      render: () => <PrimaryButton label="주문하기" loading onPress={onPress} />,
      expect: async s => { const button = s.getByRole('button'); expect(button).toBeBusy(); onPress.mockClear(); await fireEvent.press(button); expect(onPress).not.toHaveBeenCalled(); },
    },
  },
};
