;*******************************************************************************
;   DOSYA:      ADC_LIB.ASM
;   DONANIM:    PIC16F887
;   AÇIKLAMA:   EMA (Exponential Moving Average) filtreli ADC okuma kütüphanesi.
;               
;   ÖNEMLİ:     "Interrupt Safe" (Kesme Güvenli) yapıdadır. 
;               Global değişkenlere (Mevcut_LO/HI) yazarken GIE kapatılır.
;*******************************************************************************

;-------------------------------------------------------------------------------
;   FONKSİYON: ADC_INIT
;   AÇIKLAMA:  ADC modülü ayarlarını yapar. AN0 ve AN1 analog giriş.
;              Format: Sağa Dayalı (ADFM=1), Clock: Fosc/8
;-------------------------------------------------------------------------------
ADC_INIT
    BANKSEL ANSEL
    MOVLW   b'00000011'     ; AN0 ve AN1 Analog Giriş
    MOVWF   ANSEL
    
    BANKSEL TRISA
    BSF     TRISA, 0        ; TRISA<0> Input
    BSF     TRISA, 1        ; TRISA<1> Input

    BANKSEL ADCON1
    MOVLW   b'10000000'     ; Sağa Dayalı Sonuç (ADFM = 1)
    MOVWF   ADCON1

    BANKSEL ADCON0
    MOVLW   b'01000001'     ; ADC Açık, Fosc/8, Kanal 0
    MOVWF   ADCON0
    RETURN

;-------------------------------------------------------------------------------
;   FONKSİYON: ADC_PRELOAD 
;   AÇIKLAMA:  Sistem açılışında EMA filtresinin (M_SUM ve H_SUM) içini 
;              hızlıca doldurmak için 32 örnek alıp toplar. 
;              Filtrenin "ısınma" süresini yok eder.
;-------------------------------------------------------------------------------
ADC_PRELOAD
    ; --- AN0 (MEVCUT) ÖN YÜKLEME ---
    CLRF    M_SUM_LO
    CLRF    M_SUM_HI
    MOVLW   .32             ; 32 Örnek toplanacak
    MOVWF   ADC_COUNT
    
    BANKSEL ADCON0
    MOVLW   b'01000001'     ; AN0 Seç
    MOVWF   ADCON0

PRE_LOOP_M
    CALL    ADC_BEKLEME
    BSF     ADCON0, 1       ; Çevrimi Başlat (GO/DONE)
WAIT_PRE_M
    BTFSC   ADCON0, 1
    GOTO    WAIT_PRE_M

    ; Okunan değeri akümülatöre ekle
    BANKSEL ADRESL
    MOVF    ADRESL, W
    BANKSEL M_SUM_LO
    ADDWF   M_SUM_LO, F
    BTFSC   STATUS, C
    INCF    M_SUM_HI, F
    
    BANKSEL ADRESH
    MOVF    ADRESH, W
    BANKSEL M_SUM_HI
    ADDWF   M_SUM_HI, F
    
    DECFSZ  ADC_COUNT, F
    GOTO    PRE_LOOP_M

    ; --- AN1 (HEDEF) ÖN YÜKLEME ---
    CLRF    H_SUM_LO
    CLRF    H_SUM_HI
    MOVLW   .32
    MOVWF   ADC_COUNT
    
    BANKSEL ADCON0
    MOVLW   b'01000101'     ; AN1 Seç
    MOVWF   ADCON0

PRE_LOOP_H
    CALL    ADC_BEKLEME
    BSF     ADCON0, 1
WAIT_PRE_H
    BTFSC   ADCON0, 1
    GOTO    WAIT_PRE_H

    ; Okunan değeri akümülatöre ekle
    BANKSEL ADRESL
    MOVF    ADRESL, W
    BANKSEL H_SUM_LO
    ADDWF   H_SUM_LO, F
    BTFSC   STATUS, C
    INCF    H_SUM_HI, F
    
    BANKSEL ADRESH
    MOVF    ADRESH, W
    BANKSEL H_SUM_HI
    ADDWF   H_SUM_HI, F
    
    DECFSZ  ADC_COUNT, F
    GOTO    PRE_LOOP_H
    
    RETURN

;-------------------------------------------------------------------------------
;   FONKSİYON: ADC_EMA_MEVCUT (Kanal AN0)
;   ALGORİTMA: Exponential Moving Average (EMA)
;   FORMÜL:    Sum = Sum - (Sum / 32) + Yeni_Deger
;              Ortalama = Sum / 32
;   
;   NOT:       PID döngüsü Timer kesmesi içinde çalıştığı için, ana döngüde
;              hesaplanan bu verinin "Mevcut_LO/HI" değişkenlerine yazılması
;              sırasında kesmeler kapatılır (Critical Section).
;-------------------------------------------------------------------------------
ADC_EMA_MEVCUT
    ; 1. ADC Okuma (AN0)
    BANKSEL ADCON0
    MOVLW   b'01000001'     
    MOVWF   ADCON0
    CALL    ADC_BEKLEME
    BSF     ADCON0, 1
WAIT_EMA_M
    BTFSC   ADCON0, 1
    GOTO    WAIT_EMA_M

    ; 2. Ortalama Parçasını Hesapla: (Sum / 32)
    ; Sum değerini geçici değişkene al
    MOVF    M_SUM_LO, W
    MOVWF   EMA_TEMP_LO
    MOVF    M_SUM_HI, W
    MOVWF   EMA_TEMP_HI
    
    ; 5 defa sağa kaydır (2^5 = 32'ye bölmek demektir)
    MOVLW   .5
    MOVWF   ADC_COUNT
SHIFT_M
    BCF     STATUS, C
    RRF     EMA_TEMP_HI, F
    RRF     EMA_TEMP_LO, F
    DECFSZ  ADC_COUNT, F
    GOTO    SHIFT_M
    
    ; 3. Çıkarma: Sum = Sum - (Sum / 32)
    MOVF    EMA_TEMP_LO, W
    SUBWF   M_SUM_LO, F
    BTFSS   STATUS, C       ; Borç (Borrow) oluştu mu?
    DECF    M_SUM_HI, F     
    
    MOVF    EMA_TEMP_HI, W
    SUBWF   M_SUM_HI, F

    ; 4. Ekleme: Sum = Sum + Yeni_Okunan_Deger
    BANKSEL ADRESL
    MOVF    ADRESL, W
    BANKSEL M_SUM_LO
    ADDWF   M_SUM_LO, F
    BTFSC   STATUS, C
    INCF    M_SUM_HI, F
    
    BANKSEL ADRESH
    MOVF    ADRESH, W
    BANKSEL M_SUM_HI
    ADDWF   M_SUM_HI, F

    ; 5. Sonucu Çıkışa Hazırla: Çıkış = Sum / 32
    ; Henüz global değişkene yazmıyoruz, temp üzerinde hesaplıyoruz.
    MOVF    M_SUM_LO, W
    MOVWF   EMA_TEMP_LO
    MOVF    M_SUM_HI, W
    MOVWF   EMA_TEMP_HI
    
    MOVLW   .5
    MOVWF   ADC_COUNT
OUT_SHIFT_M
    BCF     STATUS, C
    RRF     EMA_TEMP_HI, F
    RRF     EMA_TEMP_LO, F
    DECFSZ  ADC_COUNT, F
    GOTO    OUT_SHIFT_M

    ; --- KRİTİK BÖLGE (CRITICAL SECTION) ---
    ; 16-bitlik verinin yarısı güncellenip diğer yarısı eski kalırsa
    ; PID rutini hatalı okuma yapar. Bunu önlemek için kesmeleri kapatıyoruz.
    
    BCF     INTCON, GIE     ; <--- KESMELERİ DURDUR
    
    MOVF    EMA_TEMP_LO, W
    MOVWF   Mevcut_LO
    MOVF    EMA_TEMP_HI, W
    MOVWF   Mevcut_HI
    
    BSF     INTCON, GIE     ; <--- KESMELERİ AÇ
    ; ---------------------------------------

    RETURN

;-------------------------------------------------------------------------------
;   FONKSİYON: ADC_EMA_HEDEF (Kanal AN1)
;   AÇIKLAMA:  AN1 kanalındaki potansiyometre için aynı EMA filtresi.
;-------------------------------------------------------------------------------
ADC_EMA_HEDEF
    ; 1. ADC Okuma (AN1)
    BANKSEL ADCON0
    MOVLW   b'01000101'     
    MOVWF   ADCON0
    CALL    ADC_BEKLEME
    BSF     ADCON0, 1
WAIT_EMA_H
    BTFSC   ADCON0, 1
    GOTO    WAIT_EMA_H

    ; 2. (Sum / 32) Hesapla
    MOVF    H_SUM_LO, W
    MOVWF   EMA_TEMP_LO
    MOVF    H_SUM_HI, W
    MOVWF   EMA_TEMP_HI
    
    MOVLW   .5
    MOVWF   ADC_COUNT
SHIFT_H
    BCF     STATUS, C
    RRF     EMA_TEMP_HI, F
    RRF     EMA_TEMP_LO, F
    DECFSZ  ADC_COUNT, F
    GOTO    SHIFT_H
    
    ; 3. Sum = Sum - (Sum/32)
    MOVF    EMA_TEMP_LO, W
    SUBWF   H_SUM_LO, F
    BTFSS   STATUS, C
    DECF    H_SUM_HI, F
    
    MOVF    EMA_TEMP_HI, W
    SUBWF   H_SUM_HI, F

    ; 4. Sum = Sum + Yeni
    BANKSEL ADRESL
    MOVF    ADRESL, W
    BANKSEL H_SUM_LO
    ADDWF   H_SUM_LO, F
    BTFSC   STATUS, C
    INCF    H_SUM_HI, F
    
    BANKSEL ADRESH
    MOVF    ADRESH, W
    BANKSEL H_SUM_HI
    ADDWF   H_SUM_HI, F

    ; 5. Çıkış = Sum / 32
    MOVF    H_SUM_LO, W
    MOVWF   EMA_TEMP_LO
    MOVF    H_SUM_HI, W
    MOVWF   EMA_TEMP_HI
    
    MOVLW   .5
    MOVWF   ADC_COUNT
OUT_SHIFT_H
    BCF     STATUS, C
    RRF     EMA_TEMP_HI, F
    RRF     EMA_TEMP_LO, F
    DECFSZ  ADC_COUNT, F
    GOTO    OUT_SHIFT_H

    ; --- KRİTİK BÖLGE ---
    BCF     INTCON, GIE     ; <--- KESME DUR
    
    MOVF    EMA_TEMP_LO, W
    MOVWF   Hedef_LO
    MOVF    EMA_TEMP_HI, W
    MOVWF   Hedef_HI
    
    BSF     INTCON, GIE     ; <--- KESME AÇ
    ; --------------------

    RETURN

;-------------------------------------------------------------------------------
;   FONKSİYON: ADC_BEKLEME
;   AÇIKLAMA:  Kapasitörün dolması için kısa bir gecikme (Acquisition Time).
;-------------------------------------------------------------------------------
ADC_BEKLEME
    NOP
    NOP
    NOP
    NOP
    RETURN