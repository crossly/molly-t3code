import { AppStorageV2 } from '@kit.ArkUI';

@ObservedV2
export class AppLifecycleState {
  @Trace inBackground: boolean = false;

  static connect(): AppLifecycleState {
    const inst = AppStorageV2.connect(AppLifecycleState, 'molly_t3_lifecycle', () => new AppLifecycleState());
    return inst !== undefined ? inst : new AppLifecycleState();
  }
}
