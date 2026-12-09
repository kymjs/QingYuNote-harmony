import { ComponentContent, UIContext } from '@kit.ArkUI'
import { EditorUiStrings } from '../common/utils/EditorUiStrings'

export interface EditorHeadingOption {
  level: number
  label: string
  iconLabel: string
}

export interface EditorHeadingPickerDialogParams {
  selectedLevel: number
  onSelect: (level: number) => void
  onDismiss: () => void
}

function headingOptions(): EditorHeadingOption[] {
  return [
    {
      level: 0,
      label: EditorUiStrings.loc('正文', 'Body', '本文'),
      iconLabel: 'T'
    },
    {
      level: 1,
      label: EditorUiStrings.loc('一级标题', 'Heading 1', '見出し1'),
      iconLabel: 'H₁'
    },
    {
      level: 2,
      label: EditorUiStrings.loc('二级标题', 'Heading 2', '見出し2'),
      iconLabel: 'H₂'
    },
    {
      level: 3,
      label: EditorUiStrings.loc('三级标题', 'Heading 3', '見出し3'),
      iconLabel: 'H₃'
    },
    {
      level: 4,
      label: EditorUiStrings.loc('四级标题', 'Heading 4', '見出し4'),
      iconLabel: 'H₄'
    },
    {
      level: 5,
      label: EditorUiStrings.loc('五级标题', 'Heading 5', '見出し5'),
      iconLabel: 'H₅'
    }
  ]
}

@Component
struct EditorHeadingPickerDialog {
  @Prop params: EditorHeadingPickerDialogParams = {
    selectedLevel: 0,
    onSelect: (_: number): void => {},
    onDismiss: (): void => {}
  }

  @Builder
  optionRow(option: EditorHeadingOption) {
    Row() {
      if (option.level === 0) {
        Column() {
          Text('T')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.params.selectedLevel === option.level ?
              $r('app.color.accent') : $r('app.color.primary_text'))
          Row()
            .width(14)
            .height(2)
            .margin({ top: 2 })
            .backgroundColor(this.params.selectedLevel === option.level ?
              $r('app.color.accent') : $r('app.color.primary_text'))
        }
        .width(36)
        .alignItems(HorizontalAlign.Center)
      } else {
        Text(option.iconLabel)
          .width(36)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.params.selectedLevel === option.level ?
            $r('app.color.accent') : $r('app.color.primary_text'))
      }
      Text(option.label)
        .fontSize(16)
        .fontColor(this.params.selectedLevel === option.level ?
          $r('app.color.accent') : $r('app.color.primary_text'))
        .fontWeight(this.params.selectedLevel === option.level ? FontWeight.Medium : FontWeight.Normal)
        .layoutWeight(1)
        .margin({ left: 8 })
      if (this.params.selectedLevel === option.level) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(18)
          .fontColor([$r('app.color.accent')])
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .onClick(() => {
      this.params.onSelect(option.level)
    })
  }

  build() {
    Column() {
      ForEach(headingOptions(), (option: EditorHeadingOption) => {
        this.optionRow(option)
      }, (option: EditorHeadingOption) => `${option.level}`)
    }
    .width('85%')
    .constraintSize({ maxWidth: 400 })
    .padding({ top: 8, bottom: 8 })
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
function buildEditorHeadingPickerDialogContent(params: EditorHeadingPickerDialogParams): void {
  EditorHeadingPickerDialog({ params: params })
}

export function showEditorHeadingPickerDialog(
  uiContext: UIContext,
  selectedLevel: number
): Promise<number | null> {
  return new Promise((resolve) => {
    let settled: boolean = false
    let holder: ComponentContent<EditorHeadingPickerDialogParams> | undefined = undefined
    const finish = (level: number | null): void => {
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
      resolve(level)
    }
    const params: EditorHeadingPickerDialogParams = {
      selectedLevel: selectedLevel,
      onSelect: (level: number): void => {
        finish(level)
      },
      onDismiss: (): void => {
        finish(null)
      }
    }
    holder = new ComponentContent(uiContext, wrapBuilder(buildEditorHeadingPickerDialogContent), params)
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
      console.error(`showEditorHeadingPickerDialog failed: ${JSON.stringify(error)}`)
      finish(null)
    }
  })
}
