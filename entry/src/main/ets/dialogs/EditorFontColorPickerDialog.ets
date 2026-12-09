import { ComponentContent, UIContext } from '@kit.ArkUI'
import { EditorMarkdownInsert } from '../common/utils/EditorMarkdownInsert'
import { EditorUiStrings } from '../common/utils/EditorUiStrings'

export interface EditorFontColorPickerDialogParams {
  onSelect: (hex: string) => void
  onDismiss: () => void
}

@Component
struct EditorFontColorPickerDialog {
  @Prop params: EditorFontColorPickerDialogParams = {
    onSelect: (_: string): void => {},
    onDismiss: (): void => {}
  }

  @Builder
  colorChip(hex: string) {
    Row() {
      Text('A')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(hex)
    }
    .width(36)
    .height(36)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(Color.White)
    .borderRadius(6)
    .border({ width: 1, color: '#E5E6E9' })
    .onClick(() => {
      this.params.onSelect(hex)
    })
  }

  build() {
    Column({ space: 12 }) {
      Text(EditorUiStrings.loc('字体颜色', 'Font color', '文字色'))
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.primary_text'))
        .width('100%')
      Row() {
        ForEach(EditorMarkdownInsert.FONT_COLOR_PALETTE, (hex: string) => {
          this.colorChip(hex)
        }, (hex: string) => hex)
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
    }
    .width('90%')
    .constraintSize({ maxWidth: 360 })
    .padding(16)
    .backgroundColor($r('app.color.card_background'))
    .borderRadius($r('app.float.card_radius'))
    .border({ width: 1, color: $r('app.color.card_border') })
    .shadow({
      radius: 20,
      color: $r('app.color.shadow_color'),
      offsetX: 0,
      offsetY: 4
    })
    .alignItems(HorizontalAlign.Start)
  }
}

@Builder
function buildEditorFontColorPickerDialogContent(params: EditorFontColorPickerDialogParams): void {
  EditorFontColorPickerDialog({ params: params })
}

export function showEditorFontColorPickerDialog(
  uiContext: UIContext
): Promise<string | null> {
  return new Promise((resolve) => {
    let settled: boolean = false
    let holder: ComponentContent<EditorFontColorPickerDialogParams> | undefined = undefined
    const finish = (hex: string | null): void => {
      if (settled) {
        return
      }
      settled = true
      if (holder !== undefined) {
        try {
          uiContext.getPromptAction().closeCustomDialog(holder)
        } catch (_) {
          // ignore
        }
      }
      resolve(hex)
    }
    const params: EditorFontColorPickerDialogParams = {
      onSelect: (hex: string): void => {
        finish(hex)
      },
      onDismiss: (): void => {
        finish(null)
      }
    }
    holder = new ComponentContent(uiContext, wrapBuilder(buildEditorFontColorPickerDialogContent), params)
    try {
      uiContext.getPromptAction().openCustomDialog(holder, {
        alignment: DialogAlignment.Center,
        autoCancel: true,
        isModal: true,
        onWillDismiss: (action: DismissDialogAction) => {
          action.dismiss()
          finish(null)
        }
      })
    } catch (error) {
      console.error(`showEditorFontColorPickerDialog failed: ${JSON.stringify(error)}`)
      finish(null)
    }
  })
}
