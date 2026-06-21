;*******************************************************************************
;   DOSYA:      DBL_MPYF.ASM
;   AÇIKLAMA:   D_mpyF (İşaretli 16x16 Bit Çarpma Fonksiyonu)
;
;   GİRİŞ:      ACCb (16-bit Çarpan) * ACCa (16-bit Çarpılan)
;   ÇIKIŞ:      32-Bit Sonuç [ACCbHI:ACCbLO:ACCcHI:ACCcLO]
;               (ACCb = Sonucun üst kelimesi, ACCc = Sonucun alt kelimesi)
;*******************************************************************************

;-------------------------------------------------------------------------------
;   MAKRO: mulMac (Çarpma Döngüsü Adımı)
;   AÇIKLAMA: "Shift and Add" (Kaydır ve Topla) algoritmasının tek bir adımı.
;             Döngü yerine makro kullanılarak hız (Cycle) optimizasyonu yapılmıştır.
;-------------------------------------------------------------------------------
mulMac  MACRO
    LOCAL   NO_ADD
    ; 1. Çarpanı (ACCd) sağa kaydır, LSB Carry'ye düşer
    rrf     ACCdHI, F       
    rrf     ACCdLO, F
    
    ; 2. Carry (LSB) 0 mı 1 mi?
    btfss   STATUS, C       
    goto    NO_ADD          ; 0 ise toplama yapma, sadece kaydır
    
    ; 3. Toplama İşlemi (Sonucun Üst Kısmına Ekleme Yapılır)
    movf    ACCaLO, W        
    addwf   ACCbLO, F       ; LSB topla
    btfsc   STATUS, C        
    incf    ACCbHI, F       ; Elde varsa MSB artır
    movf    ACCaHI, W
    addwf   ACCbHI, F       ; MSB topla
    
NO_ADD  
    ; 4. Sonucu 32-bit olarak sağa kaydır (ACCb -> ACCc)
    rrf     ACCbHI, F       
    rrf     ACCbLO, F
    rrf     ACCcHI, F
    rrf     ACCcLO, F
    ENDM

;-------------------------------------------------------------------------------
;   ANA FONKSİYON: D_mpyF (Signed Multiply)
;-------------------------------------------------------------------------------
D_mpyF
    ; 1. Girişlerin İşaretini Kontrol Et ve Pozitife Çevir
    call    S_SIGN

    ; 2. Değişkenleri Hazırla (Çarpma öncesi temizlik)
    call    setup

    ; 3. Çarpma İşlemi (16 Bit için 16 Kez Makro Çağrılır)
    mulMac ; Bit 0
    mulMac ; Bit 1
    mulMac ; ...
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac
    mulMac ; Bit 15

    ; 4. Sonuç İşaret Düzeltmesi
    ; Başlangıçta hesaplanan işaret (sign bit 7) negatifse, sonuç terslenir.
    btfss   sign, 7         
    return                  ; Sonuç pozitif kalmalı, çık.
    
    ; --- Sonucun 2'ye Tümleyenini Al (32-Bit Negatifleme) ---
    ; Önce Alt Kelime (ACCc)
    comf    ACCcLO, F       
    incf    ACCcLO, F
    btfsc   STATUS, Z       ; Taşma var mı?
    decf    ACCcHI, F
    comf    ACCcHI, F
    btfsc   STATUS, Z       ; Yine taşma var mı?
    goto    neg_B           ; Evetse üst kelimeyi (ACCb) işle
    
    ; Sadece Üst Kelimeyi (ACCb) Tersle
    comf    ACCbLO, F       
    btfsc   STATUS, Z
    decf    ACCbHI, F
    comf    ACCbHI, F
    return

neg_B   
    ; Üst Kelimenin (ACCb) 2'ye Tümleyeni
    comf    ACCbLO, F          
    incf    ACCbLO, F
    btfsc   STATUS, Z
    decf    ACCbHI, F
    comf    ACCbHI, F
    return

;-------------------------------------------------------------------------------
;   YARDIMCI: Setup
;   Çarpanı ACCd'ye kopyalar, Sonuç registerlarını temizler.
;-------------------------------------------------------------------------------
setup   
    movlw   .16             ; Sayaç (Gerekirse döngü için)
    movwf   temp
    movf    ACCbHI, W       ; Çarpanı yedekle (ACCd)
    movwf   ACCdHI
    movf    ACCbLO, W
    movwf   ACCdLO
    clrf    ACCbHI          ; Sonuç üst kısmını sıfırla
    clrf    ACCbLO
    return

;-------------------------------------------------------------------------------
;   YARDIMCI: neg_A_MPYF (Sadece A'yı Negatifle)
;-------------------------------------------------------------------------------
neg_A_MPYF   
    comf    ACCaLO, F       
    incf    ACCaLO, F
    btfsc   STATUS, Z
    decf    ACCaHI, F
    comf    ACCaHI, F
    return

;-------------------------------------------------------------------------------
;   YARDIMCI: S_SIGN (İşaret Kontrolü)
;   A ve B'nin işaretlerini XOR yapar. Sonuç negatif çıkacaksa 'sign' kaydedilir.
;   Sayılar negatifse Mutlak Değer (Pozitif) hallerine çevrilir.
;-------------------------------------------------------------------------------
S_SIGN  
    movf    ACCaHI, W
    xorwf   ACCbHI, W       ; İşaretleri karşılaştır (Biri -, biri + ise MSB=1 olur)
    movwf   sign            ; Sonuç işaretini sakla
    
    ; ACCb Negatif mi?
    btfss   ACCbHI, 7       
    goto    chek_A          ; Değilse A'ya bak
    
    ; ACCb = -ACCb (Pozitife çevir)
    comf    ACCbLO, F       
    incf    ACCbLO, F
    btfsc   STATUS, Z
    decf    ACCbHI, F
    comf    ACCbHI, F

chek_A  
    ; ACCa Negatif mi?
    btfss   ACCaHI, 7       
    return                  ; Değilse dön
    goto    neg_A_MPYF      ; Evetse pozitife çevir