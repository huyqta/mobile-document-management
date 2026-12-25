# Plugin OCR tham chiếu tới model của các hệ chữ khác, còn app chỉ đóng gói
# model Latin để giảm dung lượng. Báo cho R8 biết việc thiếu là có chủ đích.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
