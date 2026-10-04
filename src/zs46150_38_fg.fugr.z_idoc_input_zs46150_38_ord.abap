FUNCTION Z_IDOC_INPUT_ZS46150_38_ORD.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(INPUT_METHOD) TYPE  BDWFAP_PAR-INPUTMETHD
*"     VALUE(MASS_PROCESSING) TYPE  BDWFAP_PAR-MASS_PROC
*"  EXPORTING
*"     VALUE(WORKFLOW_RESULT) TYPE  BDWF_PARAM-RESULT
*"     VALUE(APPLICATION_VARIABLE) TYPE  BDWF_PARAM-APPL_VAR
*"     VALUE(IN_UPDATE_TASK) TYPE  BDWFAP_PAR-UPDATETASK
*"     VALUE(CALL_TRANSACTION_DONE) TYPE  BDWFAP_PAR-CALLTRANS
*"  TABLES
*"      IDOC_CONTRL STRUCTURE  EDIDC
*"      IDOC_DATA STRUCTURE  EDIDD
*"      IDOC_STATUS STRUCTURE  BDIDOCSTAT
*"      RETURN_VARIABLES STRUCTURE  BDWFRETVAR
*"      SERIALIZATION_INFO STRUCTURE  BDI_SER
*"  EXCEPTIONS
*"      WRONG_FUNCTION_CALLED
*"----------------------------------------------------------------------

*----------------------------------------------------------------------*
* Bloc 1 : constantes et variables
*----------------------------------------------------------------------*
  CONSTANTS: lc_mestyp  TYPE edidc-mestyp VALUE 'ZS46150_38_ORD',
             lc_seg_hdr TYPE edidd-segnam VALUE 'Z1S46150_38_HDR',
             lc_seg_itm TYPE edidd-segnam VALUE 'Z1S46150_38_ITM'.

  DATA: ls_hdr        TYPE z1s46150_38_hdr,
        ls_itm        TYPE z1s46150_38_itm,
        ls_order_hdr  TYPE bapisdhd1,
        lt_items      TYPE STANDARD TABLE OF bapisditm,
        lt_partners   TYPE STANDARD TABLE OF bapiparnr,
        lt_schedules  TYPE STANDARD TABLE OF bapischdl,
        lt_return     TYPE STANDARD TABLE OF bapiret2,
        ls_msg        TYPE bapiret2,
        lv_vbeln      TYPE bapivbeln-vbeln,
        lv_kunnr      TYPE kunnr,
        lv_matnr      TYPE matnr,
        lv_posnr      TYPE posnr_va,
        lv_hdr_found  TYPE abap_bool,
        lv_error      TYPE abap_bool,
        ls_log        TYPE zs46150_38_log.

  in_update_task        = space.
  call_transaction_done = space.
  workflow_result       = 0.

*----------------------------------------------------------------------*
* Bloc 2 : boucle sur les IDocs et lecture des segments
*----------------------------------------------------------------------*
  LOOP AT idoc_contrl.

    IF idoc_contrl-mestyp <> lc_mestyp.
      RAISE wrong_function_called.
    ENDIF.

    CLEAR: ls_hdr, ls_itm, ls_order_hdr, lt_items, lt_partners,
           lt_schedules, lt_return, ls_msg, lv_vbeln, lv_kunnr,
           lv_hdr_found, lv_error, ls_log.

    LOOP AT idoc_data WHERE docnum = idoc_contrl-docnum.
      CASE idoc_data-segnam.

        WHEN lc_seg_hdr.
          ls_hdr = idoc_data-sdata.
          lv_hdr_found = abap_true.

        WHEN lc_seg_itm.
          ls_itm = idoc_data-sdata.

          lv_posnr = condense( ls_itm-posnr ).

          CALL FUNCTION 'CONVERSION_EXIT_MATN1_INPUT'
            EXPORTING
              input        = ls_itm-matnr
            IMPORTING
              output       = lv_matnr
            EXCEPTIONS
              length_error = 1
              OTHERS       = 2.
          IF sy-subrc <> 0.
            lv_matnr = ls_itm-matnr.
          ENDIF.

          APPEND INITIAL LINE TO lt_items ASSIGNING FIELD-SYMBOL(<ls_item>).
          <ls_item>-itm_number = lv_posnr.
          <ls_item>-material   = lv_matnr.

          APPEND INITIAL LINE TO lt_schedules ASSIGNING FIELD-SYMBOL(<ls_sched>).
          <ls_sched>-itm_number = lv_posnr.
          <ls_sched>-sched_line = '0001'.
          TRY.
              <ls_sched>-req_qty = condense( ls_itm-menge ).
            CATCH cx_sy_conversion_no_number cx_sy_conversion_overflow.
              lv_error = abap_true.
              ls_msg-message = |Quantite invalide au poste { lv_posnr }|.
          ENDTRY.
          IF lv_error = abap_false AND <ls_sched>-req_qty <= 0.
            lv_error = abap_true.
            ls_msg-message = |Quantite nulle au poste { lv_posnr }|.
          ENDIF.

      ENDCASE.
    ENDLOOP.

*----------------------------------------------------------------------*
* Bloc 3 : controles, preparation de l'en-tete et appel de la BAPI
*----------------------------------------------------------------------*
    IF lv_error = abap_false AND
       ( lv_hdr_found = abap_false OR lt_items IS INITIAL ).
      lv_error = abap_true.
      ls_msg-message = 'IDoc incomplet : en-tete ou postes manquants'.
    ENDIF.

    IF lv_error = abap_false.

      CALL FUNCTION 'CONVERSION_EXIT_AUART_INPUT'
        EXPORTING
          input  = ls_hdr-auart
        IMPORTING
          output = ls_order_hdr-doc_type.

      ls_order_hdr-sales_org  = ls_hdr-vkorg.
      ls_order_hdr-distr_chan = ls_hdr-vtweg.
      ls_order_hdr-division   = ls_hdr-spart.
      ls_order_hdr-purch_no_c = ls_hdr-ext_ref.
      IF ls_hdr-vdatu CO '0123456789'.
        ls_order_hdr-req_date_h = ls_hdr-vdatu.
      ENDIF.

      CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
        EXPORTING
          input  = ls_hdr-kunnr
        IMPORTING
          output = lv_kunnr.

      APPEND VALUE #( partn_role = 'AG'
                      partn_numb = lv_kunnr ) TO lt_partners.

      CALL FUNCTION 'BAPI_SALESORDER_CREATEFROMDAT2'
        EXPORTING
          order_header_in    = ls_order_hdr
        IMPORTING
          salesdocument      = lv_vbeln
        TABLES
          return             = lt_return
          order_items_in     = lt_items
          order_partners     = lt_partners
          order_schedules_in = lt_schedules.

      LOOP AT lt_return INTO ls_msg WHERE type CA 'EA'.
        lv_error = abap_true.
        EXIT.
      ENDLOOP.

      IF lv_error = abap_false.
        IF lv_vbeln IS INITIAL.
          lv_error = abap_true.
          ls_msg-message = 'Commande non creee (aucun numero retourne)'.
        ELSE.
          READ TABLE lt_return INTO ls_msg
               WITH KEY type = 'S' id = 'V1' number = '311'.
          IF sy-subrc <> 0.
            CLEAR ls_msg.
            ls_msg-message = |Commande { lv_vbeln } creee|.
          ENDIF.
        ENDIF.
      ENDIF.

    ENDIF.

*----------------------------------------------------------------------*
* Bloc 4 : log, commit / rollback et statut de l'IDoc
*----------------------------------------------------------------------*
    TRY.
        ls_log-log_id = cl_system_uuid=>create_uuid_x16_static( ).
      CATCH cx_uuid_error.
        lv_error = abap_true.
    ENDTRY.

    ls_log-docnum  = idoc_contrl-docnum.
    ls_log-ext_ref = ls_hdr-ext_ref.
    ls_log-kunnr   = lv_kunnr.
    ls_log-vkorg   = ls_hdr-vkorg.
    ls_log-message = ls_msg-message.
    ls_log-erdat   = sy-datum.
    ls_log-erzet   = sy-uzeit.
    ls_log-ernam   = sy-uname.

    IF lv_error = abap_true.
      CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.
      ls_log-status = 'E'.
      INSERT zs46150_38_log FROM @ls_log.
    ELSE.
      ls_log-status = 'S'.
      ls_log-vbeln  = lv_vbeln.
      INSERT zs46150_38_log FROM @ls_log.
      CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
        EXPORTING
          wait = abap_true.
    ENDIF.

    CLEAR idoc_status.
    idoc_status-docnum = idoc_contrl-docnum.
    IF lv_error = abap_true.
      idoc_status-status = '51'.
      idoc_status-msgty  = 'E'.
    ELSE.
      idoc_status-status = '53'.
      idoc_status-msgty  = 'S'.
    ENDIF.

    IF ls_msg-id IS NOT INITIAL.
      idoc_status-msgid = ls_msg-id.
      idoc_status-msgno = ls_msg-number.
      idoc_status-msgv1 = ls_msg-message_v1.
      idoc_status-msgv2 = ls_msg-message_v2.
      idoc_status-msgv3 = ls_msg-message_v3.
      idoc_status-msgv4 = ls_msg-message_v4.
    ELSE.
      idoc_status-msgid = '00'.
      idoc_status-msgno = '398'.
      idoc_status-msgv1 = ls_msg-message+0(50).
      idoc_status-msgv2 = ls_msg-message+50(50).
      idoc_status-msgv3 = ls_msg-message+100(50).
      idoc_status-msgv4 = ls_msg-message+150(50).
    ENDIF.
    APPEND idoc_status.

    CLEAR return_variables.
    return_variables-doc_number = idoc_contrl-docnum.
    IF lv_error = abap_true.
      workflow_result = 99999.
      return_variables-wf_param = 'Error_IDOCs'.
      APPEND return_variables.
    ELSE.
      return_variables-wf_param = 'Processed_IDOCs'.
      APPEND return_variables.
      return_variables-wf_param   = 'Appl_Objects'.
      return_variables-doc_number = lv_vbeln.
      APPEND return_variables.
    ENDIF.

  ENDLOOP.




ENDFUNCTION.
