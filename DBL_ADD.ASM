;*******************************************************************************
;   DOSYA:      DBL_ADD.ASM
;   DONANIM:    PIC16F887
;   AÇIKLAMA:   16-Bit İşaretli Toplama ve Çıkarma İşlemleri
;   
;   FONKSİYONLAR:
;       1. D_add: 16-Bit Toplama (ACCb = ACCb + ACCa)
;       2. D_sub: 16-Bit Çıkarma (ACCb = ACCb - ACCa)
;*******************************************************************************

;-------------------------------------------------------------------------------
;   FONKSİYON: D_sub (16-Bit Çıkarma)
;   GİRİŞ:     ACCb (Eksilen), ACCa (Çıkan)
;   ÇIKIŞ:     ACCb (Sonuç)
;   MANTIK:    A - B = A + (-B) mantığı kullanılır.
;-------------------------------------------------------------------------------
D_sub   
    call    neg_A           ; ACCa'nın işaretini tersle (2'ye tümleyen al)
                            ; İşlem ACCb + (-ACCa) şekline döner.
                            ; Kod akışı doğrudan D_add fonksiyonuna girer.

;-------------------------------------------------------------------------------
;   FONKSİYON: D_add (16-Bit Toplama)
;   GİRİŞ:     ACCb, ACCa
;   ÇIKIŞ:     ACCb (Sonuç = ACCb + ACCa)
;-------------------------------------------------------------------------------
D_add   
    ; --- Düşük Bayt (Low Byte) Toplama ---
    movf    ACCaLO, W
    addwf   ACCbLO, F       ; ACCbLO = ACCbLO + ACCaLO
    
    ; --- Elde (Carry) Kontrolü ---
    btfsc   STATUS, C       ; Eğer toplama sonucu taştıysa (C=1)
    incf    ACCbHI, F       ; Yüksek baytı (High Byte) 1 artır

    ; --- Yüksek Bayt (High Byte) Toplama ---
    movf    ACCaHI, W
    addwf   ACCbHI, F       ; ACCbHI = ACCbHI + ACCaHI
    return

;-------------------------------------------------------------------------------
;   YARDIMCI: neg_A (A Sayısının Negatifini Al)
;   İŞLEM:    ACCa = -ACCa (2's Complement: Tersle + 1 ekle)
;-------------------------------------------------------------------------------
neg_A   
    comf    ACCaLO, F       ; Low byte'ı tersle (NOT işlemi)
    incf    ACCaLO, F       ; 1 ekle
    
    btfsc   STATUS, Z       ; Eğer Low byte taşarak 0 olduysa (Z=1)
    decf    ACCaHI, F       ; High byte'tan borç düş (veya tersleme öncesi azalt)
    
    comf    ACCaHI, F       ; High byte'ı tersle
    return