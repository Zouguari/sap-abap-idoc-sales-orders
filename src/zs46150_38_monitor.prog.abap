*&---------------------------------------------------------------------*
*& Report ZS46150_38_MONITOR
*& Monitoring de l'interface IDoc commandes clients (ZS46150_38_ORD)
*& - ALV sur la table de log ZS46150_38_LOG
*& - double-clic : DOCNUM -> IDoc, VBELN -> VA03
*& - bouton REPROC : retraitement des IDocs en erreur
*&     statut 51 (erreur)  -> RBDMANI2
*&     statut 69 (edite)   -> RBDAGAIE
*&---------------------------------------------------------------------*
REPORT zs46150_38_monitor.

TABLES zs46150_38_log.

*----------------------------------------------------------------------*
* Bloc 1 : ecran de selection
*----------------------------------------------------------------------*
SELECT-OPTIONS: s_erdat  FOR zs46150_38_log-erdat,
                s_status FOR zs46150_38_log-status,
                s_kunnr  FOR zs46150_38_log-kunnr,
                s_extref FOR zs46150_38_log-ext_ref,
                s_docnum FOR zs46150_38_log-docnum.

*----------------------------------------------------------------------*
* Bloc 2 : types et donnees globales
*----------------------------------------------------------------------*
CONSTANTS gc_mestyp TYPE edi_mestyp VALUE 'ZS46150_38_ORD'.

TYPES: BEGIN OF ty_out,
         icon    TYPE icon_d,
         docnum  TYPE zs46150_38_log-docnum,
         ext_ref TYPE zs46150_38_log-ext_ref,
         kunnr   TYPE zs46150_38_log-kunnr,
         vkorg   TYPE zs46150_38_log-vkorg,
         vbeln   TYPE zs46150_38_log-vbeln,
         status  TYPE zs46150_38_log-status,
         message TYPE zs46150_38_log-message,
         erdat   TYPE zs46150_38_log-erdat,
         erzet   TYPE zs46150_38_log-erzet,
         ernam   TYPE zs46150_38_log-ernam,
       END OF ty_out.

DATA: gt_out TYPE STANDARD TABLE OF ty_out WITH EMPTY KEY,
      go_alv TYPE REF TO cl_salv_table.

*----------------------------------------------------------------------*
* Bloc 3 : definition de la classe locale
*----------------------------------------------------------------------*
CLASS lcl_report DEFINITION FINAL.
  PUBLIC SECTION.
    CLASS-METHODS:
      get_data,
      display,
      on_double_click FOR EVENT double_click OF cl_salv_events_table
        IMPORTING row column,
      on_user_command FOR EVENT added_function OF cl_salv_events_table
        IMPORTING e_salv_function.
  PRIVATE SECTION.
    CLASS-METHODS reprocess.
ENDCLASS.

*----------------------------------------------------------------------*
* Bloc 4 : implementation
*----------------------------------------------------------------------*
CLASS lcl_report IMPLEMENTATION.

  METHOD get_data.
    CLEAR gt_out.

    SELECT docnum, ext_ref, kunnr, vkorg, vbeln, status,
           message, erdat, erzet, ernam
      FROM zs46150_38_log
      WHERE erdat   IN @s_erdat
        AND status  IN @s_status
        AND kunnr   IN @s_kunnr
        AND ext_ref IN @s_extref
        AND docnum  IN @s_docnum
      ORDER BY erdat DESCENDING, erzet DESCENDING
      INTO CORRESPONDING FIELDS OF TABLE @gt_out.

    LOOP AT gt_out ASSIGNING FIELD-SYMBOL(<ls_out>).
      <ls_out>-icon = COND #( WHEN <ls_out>-status = 'S'
                              THEN icon_green_light
                              ELSE icon_red_light ).
    ENDLOOP.
  ENDMETHOD.

  METHOD display.
    TRY.
        cl_salv_table=>factory(
          IMPORTING r_salv_table = go_alv
          CHANGING  t_table      = gt_out ).
      CATCH cx_salv_msg INTO DATA(lx_msg).
        MESSAGE lx_msg TYPE 'E'.
    ENDTRY.

    go_alv->set_screen_status(
      report        = sy-repid
      pfstatus      = 'ZMONITOR'
      set_functions = cl_salv_table=>c_functions_all ).

    go_alv->get_selections( )->set_selection_mode(
      if_salv_c_selection_mode=>row_column ).

    DATA(lo_columns) = go_alv->get_columns( ).
    lo_columns->set_optimize( abap_true ).

    TRY.
        DATA(lo_col) = CAST cl_salv_column_table(
                         lo_columns->get_column( 'ICON' ) ).
        lo_col->set_icon( if_salv_c_bool_sap=>true ).
        lo_col->set_short_text( 'Feu' ).
        lo_col->set_medium_text( 'Feu' ).
        lo_col->set_long_text( 'Feu' ).
      CATCH cx_salv_not_found.
    ENDTRY.

    go_alv->get_display_settings( )->set_striped_pattern( abap_true ).
    go_alv->get_display_settings( )->set_list_header(
      'Monitoring interface IDoc commandes' ).

    SET HANDLER on_double_click on_user_command FOR go_alv->get_event( ).

    go_alv->display( ).
  ENDMETHOD.

  METHOD on_double_click.
    READ TABLE gt_out INTO DATA(ls_out) INDEX row.
    CHECK sy-subrc = 0.

    CASE column.
      WHEN 'DOCNUM'.
        CALL FUNCTION 'EDI_DOCUMENT_TREE_DISPLAY'
          EXPORTING
            docnum = ls_out-docnum
          EXCEPTIONS
            OTHERS = 1.
        IF sy-subrc <> 0.
          MESSAGE 'IDoc introuvable' TYPE 'S' DISPLAY LIKE 'E'.
        ENDIF.

      WHEN 'VBELN'.
        IF ls_out-vbeln IS INITIAL.
          MESSAGE 'Pas de commande : IDoc en erreur' TYPE 'S' DISPLAY LIKE 'W'.
        ELSE.
          SET PARAMETER ID 'AUN' FIELD ls_out-vbeln.
          CALL TRANSACTION 'VA03' WITH AUTHORITY-CHECK AND SKIP FIRST SCREEN.
        ENDIF.
    ENDCASE.
  ENDMETHOD.

  METHOD on_user_command.
    CASE e_salv_function.
      WHEN 'REPROC'.
        reprocess( ).
    ENDCASE.
  ENDMETHOD.

  METHOD reprocess.
    DATA: lt_docnum_51   TYPE RANGE OF edi_docnum,
          lt_docnum_69   TYPE RANGE OF edi_docnum,
          lt_mestyp      TYPE RANGE OF edi_mestyp,
          lt_all         TYPE STANDARD TABLE OF edi_docnum WITH EMPTY KEY,
          lv_idoc_status TYPE edi_status,
          lv_answer      TYPE c LENGTH 1,
          lv_ok          TYPE i,
          lv_ko          TYPE i.

    " 1. Lignes selectionnees
    DATA(lt_rows) = go_alv->get_selections( )->get_selected_rows( ).
    IF lt_rows IS INITIAL.
      MESSAGE 'Selectionnez au moins une ligne en erreur' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.

    " 2. Tri des IDocs selon leur statut actuel (51 ou 69)
    LOOP AT lt_rows INTO DATA(lv_row).
      READ TABLE gt_out INTO DATA(ls_out) INDEX lv_row.
      CHECK sy-subrc = 0 AND ls_out-status = 'E'.

      CLEAR lv_idoc_status.
      SELECT SINGLE status FROM edidc
        WHERE docnum = @ls_out-docnum
          AND mestyp = @gc_mestyp
        INTO @lv_idoc_status.
      CHECK sy-subrc = 0.

      CASE lv_idoc_status.
        WHEN '51'.
          APPEND VALUE #( sign = 'I' option = 'EQ' low = ls_out-docnum ) TO lt_docnum_51.
          APPEND ls_out-docnum TO lt_all.
        WHEN '69'.
          APPEND VALUE #( sign = 'I' option = 'EQ' low = ls_out-docnum ) TO lt_docnum_69.
          APPEND ls_out-docnum TO lt_all.
      ENDCASE.
    ENDLOOP.

    SORT lt_docnum_51 BY low.
    DELETE ADJACENT DUPLICATES FROM lt_docnum_51 COMPARING low.
    SORT lt_docnum_69 BY low.
    DELETE ADJACENT DUPLICATES FROM lt_docnum_69 COMPARING low.
    SORT lt_all.
    DELETE ADJACENT DUPLICATES FROM lt_all.

    IF lt_all IS INITIAL.
      MESSAGE 'Aucun IDoc a retraiter (statut 51 ou 69 requis)' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.

    " 3. Confirmation
    CALL FUNCTION 'POPUP_TO_CONFIRM'
      EXPORTING
        titlebar              = 'Retraitement'
        text_question         = 'Retraiter les IDocs en erreur selectionnes ?'
        text_button_1         = 'Oui'
        text_button_2         = 'Non'
        display_cancel_button = abap_false
      IMPORTING
        answer                = lv_answer
      EXCEPTIONS
        OTHERS                = 1.
    IF sy-subrc <> 0 OR lv_answer <> '1'.
      RETURN.
    ENDIF.

    " 4a. Statut 51 : retraitement des IDocs en erreur
    IF lt_docnum_51 IS NOT INITIAL.
      APPEND VALUE #( sign = 'I' option = 'EQ' low = gc_mestyp ) TO lt_mestyp.
      SUBMIT rbdmani2
        WITH so_docnu IN lt_docnum_51
        WITH so_mesty IN lt_mestyp
        WITH p_output = space
        EXPORTING LIST TO MEMORY
        AND RETURN.
      CALL FUNCTION 'LIST_FREE_MEMORY'.
    ENDIF.

    " 4b. Statut 69 : retraitement des IDocs edites
    IF lt_docnum_69 IS NOT INITIAL.
      SUBMIT rbdagaie
        WITH p_idoc   IN lt_docnum_69
        WITH p_direct = '2'
        WITH p_output = space
        EXPORTING LIST TO MEMORY
        AND RETURN.
      CALL FUNCTION 'LIST_FREE_MEMORY'.
    ENDIF.

    " 5. Bilan : relecture du statut de chaque IDoc
    LOOP AT lt_all INTO DATA(lv_docnum).
      CLEAR lv_idoc_status.
      SELECT SINGLE status FROM edidc
        WHERE docnum = @lv_docnum
        INTO @lv_idoc_status.
      IF lv_idoc_status = '53'.
        lv_ok += 1.
      ELSE.
        lv_ko += 1.
      ENDIF.
    ENDLOOP.

    " 6. Rafraichissement de l'ALV et message de resultat
    get_data( ).
    go_alv->refresh( ).

    IF lv_ko = 0.
      MESSAGE |Retraitement : { lv_ok } succes, 0 echec| TYPE 'S'.
    ELSE.
      MESSAGE |Retraitement : { lv_ok } succes, { lv_ko } echec(s)| TYPE 'S' DISPLAY LIKE 'W'.
    ENDIF.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
* Bloc 5 : traitement principal
*----------------------------------------------------------------------*
START-OF-SELECTION.
  lcl_report=>get_data( ).

  IF gt_out IS INITIAL.
    MESSAGE 'Aucune entree de log trouvee' TYPE 'S' DISPLAY LIKE 'W'.
    RETURN.
  ENDIF.

  lcl_report=>display( ).
