import HarnessCore
import SwiftUI

struct ValidationFailureClassificationView: View {
    let assessment: ValidationFailureAssessment

    var body: some View {
        FactoryAttention(title: assessment.title,
                         lines: [assessment.nextAction] + (assessment.permitsCodeChanges ? []
                             : ["環境を再確認するまでは、AIのコード修正と制作計画の変更を開始しません。"]),
                         isFailure: !assessment.permitsCodeChanges)
    }
}
